package com.farfarfun.funread.help

import com.farfarfun.funread.appCtx
import android.webkit.WebSettings
import androidx.annotation.Keep
import cn.hutool.core.codec.Base64
import com.farfarfun.funread.model.NativeCore
import com.script.rhino.rhinoContext
import com.script.rhino.rhinoContextOrNull
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppConst.dateFormat
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.http.BackstageWebView
import com.farfarfun.funread.help.http.CookieManager.cookieJarHeader
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.help.http.SSLHelper
import com.farfarfun.funread.help.http.StrResponse
import com.farfarfun.funread.help.source.SourceVerificationHelp
import com.farfarfun.funread.help.source.getSourceType
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.analyzeRule.QueryTTF
import com.farfarfun.funread.ui.association.OpenUrlConfirmActivity
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.ChineseUtils
import com.farfarfun.funread.utils.EncoderUtils
import com.farfarfun.funread.utils.decodeScriptHex
import com.farfarfun.funread.utils.encodeScriptHex
import com.farfarfun.funread.utils.encodeScriptForm
import com.farfarfun.funread.utils.EncodingDetect
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.help.source.decodeRuleMap
import com.farfarfun.funread.utils.HtmlFormatter
import com.farfarfun.funread.utils.JsURL
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.publish
import com.farfarfun.funread.utils.externalCache
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isMainThread
import com.farfarfun.funread.utils.longToastOnUi
import com.farfarfun.funread.utils.mapAsync
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.asFlow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import okio.use
import org.jsoup.Connection
import org.jsoup.Jsoup
import java.io.File
import java.net.URLEncoder
import java.nio.charset.Charset
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.SimpleTimeZone
import java.util.UUID
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/**
 * js扩展类, 在js中通过java变量调用
 * 添加方法，请更新文档 app/src/main/assets/web/help/md/jsHelp.md
 * 所有对于文件的读写删操作都是相对路径,只能操作阅读缓存内的文件
 * /android/data/{package}/cache/...
 */
@Keep
@Suppress("unused")
interface JsExtensions : JsEncodeUtils {

    fun getSource(): BaseSource?

    private val context: CoroutineContext
        get() = rhinoContext.coroutineContext ?: EmptyCoroutineContext

    /**
     * 访问网络,返回String
     */
    fun ajax(url: Any): String? {
        val address = (if (url is List<*>) url.firstOrNull() else url).toString()
        return requestText(address, "ajax($address)").body
    }

    /**
     * 并发访问网络
     */
    fun ajaxAll(urlList: Array<String>): Array<StrResponse> {
        return runBlocking(context) {
            urlList.asFlow().mapAsync(AppConfig.threadCount) { url ->
                val analyzeUrl = AnalyzeUrl(
                    url,
                    source = getSource(),
                    coroutineContext = coroutineContext
                )
                analyzeUrl.getStrResponseAwait()
            }.flowOn(IO).toList().toTypedArray()
        }
    }

    /**
     * 访问网络,返回Response<String>
     */
    fun connect(urlStr: String): StrResponse = requestText(urlStr, "connect($urlStr)")

    fun connect(urlStr: String, header: String?): StrResponse =
        requestText(urlStr, "ajax($urlStr,$header)", decodeRuleMap(header))

    private fun requestText(url: String, label: String, headers: Map<String, String>? = null): StrResponse {
        val request = AnalyzeUrl(url, headerMapF = headers, source = getSource(), coroutineContext = context)
        return kotlin.runCatching { request.getStrResponse() }.getOrElse {
            rhinoContext.ensureActive()
            AppLog.put("$label error\n${it.localizedMessage}", it)
            StrResponse(request.url, it.stackTraceStr)
        }
    }

    fun webView(html: String?, url: String?, js: String?) =
        loadWeb("webView", html, url, js)

    fun webViewGetSource(html: String?, url: String?, js: String?, sourceRegex: String) =
        loadWeb("webViewGetSource", html, url, js, sourceRegex = sourceRegex)

    fun webViewGetOverrideUrl(html: String?, url: String?, js: String?, overrideUrlRegex: String) =
        loadWeb("webViewGetOverrideUrl", html, url, js, overrideUrlRegex = overrideUrlRegex)

    private fun loadWeb(
        name: String, html: String?, url: String?, js: String?,
        sourceRegex: String? = null, overrideUrlRegex: String? = null
    ): String? {
        check(!isMainThread) { "$name must be called on a background thread" }
        return runBlocking(context) {
            val source = getSource()
            BackstageWebView(
                url = url, html = html, javaScript = js,
                headerMap = source?.getHeaderMap(true), tag = source?.getKey(),
                sourceRegex = sourceRegex, overrideUrlRegex = overrideUrlRegex
            ).getStrResponse().body
        }
    }

    /**
     * 使用内置浏览器打开链接，手动验证网站防爬
     * @param url 要打开的链接
     * @param title 浏览器页面的标题
     */
    fun startBrowser(url: String, title: String) {
        rhinoContext.ensureActive()
        SourceVerificationHelp.startBrowser(getSource(), url, title)
    }

    /**
     * 使用内置浏览器打开链接，并等待网页结果
     */
    fun startBrowserAwait(url: String, title: String, refetchAfterSuccess: Boolean): StrResponse {
        rhinoContext.ensureActive()
        val body = SourceVerificationHelp.getVerificationResult(
            getSource(), url, title, true, refetchAfterSuccess
        )
        return StrResponse(url, body)
    }

    fun startBrowserAwait(url: String, title: String): StrResponse {
        return startBrowserAwait(url, title, true)
    }

    /**
     * 打开图片验证码对话框，等待返回验证结果
     */
    fun getVerificationCode(imageUrl: String): String {
        rhinoContext.ensureActive()
        return SourceVerificationHelp.getVerificationResult(getSource(), imageUrl, "", false)
    }

    /**
     * 可从网络，本地文件(阅读私有数据目录相对路径)导入JavaScript脚本
     */
    fun importScript(path: String): String {
        val result = when {
            path.startsWith("http") -> cacheFile(path)
            else -> readTxtFile(path)
        }
        if (result.isBlank()) throw NoStackTraceException("$path 内容获取失败或者为空")
        return result
    }

    /**
     * 缓存以文本方式保存的文件 如.js .txt等
     * @param urlStr 网络文件的链接
     * @return 返回缓存后的文件内容
     */
    fun cacheFile(urlStr: String): String {
        return cacheFile(urlStr, 0)
    }

    /**
     * 缓存以文本方式保存的文件 如.js .txt等
     * @param saveTime 缓存时间，单位：秒
     */
    fun cacheFile(urlStr: String, saveTime: Int): String {
        val key = md5Encode16(urlStr)
        val cachePath = CacheManager.get(key)
        return if (
            cachePath.isNullOrBlank() ||
            !getFile(cachePath).exists()
        ) {
            val path = downloadFile(urlStr)
            log("首次下载 $urlStr >> $path")
            CacheManager.put(key, path, saveTime)
            readTxtFile(path)
        } else {
            readTxtFile(cachePath)
        }
    }

    /**
     *js实现读取cookie
     */
    fun getCookie(tag: String): String {
        return getCookie(tag, null)
    }

    fun getCookie(tag: String, key: String?): String {
        return if (key != null) {
            CookieStore.getKey(tag, key)
        } else {
            CookieStore.getCookie(tag)
        }
    }

    /**
     * 下载文件
     * @param url 下载地址:可带参数type
     * @return 下载的文件相对路径
     */
    fun downloadFile(url: String): String {
        rhinoContext.ensureActive()
        val analyzeUrl = AnalyzeUrl(url, source = getSource(), coroutineContext = context)
        val rawType = analyzeUrl.type ?: UrlUtil.getSuffix(url)
        val type = UrlUtil.downloadType(rawType).ifEmpty { "bin" }
        return analyzeUrl.getInputStream().use { saveDownload(url, type, it) }
    }

    private fun saveDownload(url: String, type: String, data: java.io.InputStream): String {
        val cache = appCtx.externalCache
        val name = "${MD5Utils.md5Encode16(url)}.$type"
        val file = File(cache, name)
        if (file.canonicalFile.parentFile != cache.canonicalFile) throw SecurityException("非法路径")
        file.publish(data) { rhinoContextOrNull?.ensureActive() }
        return "/$name"
    }

    /**
     * 实现16进制字符串转文件
     * @param content 需要转成文件的16进制字符串
     * @param url 通过url里的参数来判断文件类型
     * @return 相对路径
     */
    @Deprecated(
        "Deprecated",
        ReplaceWith("downloadFile(url)")
    )
    fun downloadFile(content: String, url: String): String {
        rhinoContext.ensureActive()
        val rawType = AnalyzeUrl(url, source = getSource(), coroutineContext = context).type
            ?: return ""
        val type = UrlUtil.downloadType(rawType)
        if (type.isEmpty()) return ""
        val bytes = decodeScriptHex(content) ?: return ""
        return saveDownload(url, type, bytes.inputStream())
    }

    fun get(urlStr: String, headers: Map<String, String>) = request(urlStr, headers, Connection.Method.GET)

    fun head(urlStr: String, headers: Map<String, String>) = request(urlStr, headers, Connection.Method.HEAD)

    fun post(urlStr: String, body: String, headers: Map<String, String>) =
        request(urlStr, headers, Connection.Method.POST, body)

    private fun request(
        url: String, headers: Map<String, String>, method: Connection.Method, body: String? = null
    ): Connection.Response {
        val source = getSource()
        val requestHeaders = if (source?.enabledCookieJar == true) headers + (cookieJarHeader to "1") else headers
        return ConcurrentRateLimiter(source).withLimitBlocking {
            rhinoContext.ensureActive()
            Jsoup.connect(url)
                .sslSocketFactory(SSLHelper.unsafeSSLSocketFactory)
                .ignoreContentType(true)
                .followRedirects(false)
                .apply { if (body != null) requestBody(body) }
                .headers(requestHeaders)
                .method(method)
                .execute()
        }
    }

    /* Str转ByteArray */
    fun strToBytes(str: String): ByteArray {
        return str.toByteArray(charset("UTF-8"))
    }

    fun strToBytes(str: String, charset: String): ByteArray {
        return str.toByteArray(charset(charset))
    }

    /* ByteArray转Str */
    fun bytesToStr(bytes: ByteArray): String {
        return String(bytes, charset("UTF-8"))
    }

    fun bytesToStr(bytes: ByteArray, charset: String): String {
        return String(bytes, charset(charset))
    }

    /**
     * js实现base64解码,不能删
     */
    fun base64Decode(str: String?): String {
        return base64Decode(str, "UTF-8")
    }

    fun base64Decode(str: String?, charset: String): String {
        val encoding = charset(charset)
        if (!str.isNullOrBlank()) {
            EncoderUtils.nativeBase64Decode(str, 0)?.let { return it.toString(encoding) }
        }
        return Base64.decodeStr(str, encoding)
    }

    fun base64Decode(str: String, flags: Int): String {
        return EncoderUtils.base64Decode(str, flags)
    }

    fun base64DecodeToByteArray(str: String?): ByteArray? {
        if (str.isNullOrBlank()) {
            return null
        }
        return EncoderUtils.base64DecodeToByteArray(str, 0)
    }

    fun base64DecodeToByteArray(str: String?, flags: Int): ByteArray? {
        if (str.isNullOrBlank()) {
            return null
        }
        return EncoderUtils.base64DecodeToByteArray(str, flags)
    }

    fun base64Encode(str: String): String? {
        return EncoderUtils.base64Encode(str, 2)
    }

    fun base64Encode(str: String, flags: Int): String? {
        return EncoderUtils.base64Encode(str, flags)
    }

    /* HexString 解码为字节数组 */
    fun hexDecodeToByteArray(hex: String): ByteArray? {
        return decodeScriptHex(hex)
    }

    /* hexString 解码为utf8String*/
    fun hexDecodeToString(hex: String): String? {
        if (hex.isEmpty()) return ""
        return hexDecodeToByteArray(hex)?.toString(Charsets.UTF_8)
    }

    /* utf8 编码为hexString */
    fun hexEncodeToString(utf8: String): String? {
        return encodeScriptHex(utf8.toByteArray())
    }

    /**
     * 格式化时间
     */
    fun timeFormatUTC(time: Long, format: String, sh: Int): String? {
        val utc = SimpleTimeZone(sh, "UTC")
        return SimpleDateFormat(format, Locale.getDefault()).run {
            timeZone = utc
            format(Date(time))
        }
    }

    /**
     * 时间格式化
     */
    fun timeFormat(time: Long): String {
        return dateFormat(time)
    }

    fun encodeURI(str: String): String = encodeURI(str, "UTF-8")

    fun encodeURI(str: String, enc: String): String {
        if (enc.equals("UTF-8", ignoreCase = true)) return encodeScriptForm(str)
        return try {
            URLEncoder.encode(str, enc)
        } catch (e: Exception) {
            ""
        }
    }

    fun htmlFormat(str: String): String {
        return HtmlFormatter.formatKeepImg(str)
    }

    fun t2s(text: String): String {
        return ChineseUtils.t2s(text)
    }

    fun s2t(text: String): String {
        return ChineseUtils.s2t(text)
    }

    fun getWebViewUA(): String {
        return WebSettings.getDefaultUserAgent(appCtx)
    }

//****************文件操作******************//

    /**
     * 获取本地文件
     * @param path 相对路径
     * @return File
     */
    fun getFile(path: String): File = scriptFile(path, false)

    private fun scriptFile(path: String, child: Boolean): File {
        val root = appCtx.externalCache.canonicalPath
        return File(NativeCore.scriptFile(root, path.toCharArray(), child) ?: throw SecurityException("非法路径"))
    }

    fun readFile(path: String): ByteArray? = getFile(path).takeIf { it.exists() }?.readBytes()

    private fun fileText(bytes: ByteArray): String =
        String(bytes, charset(NativeCore.detectCharset(bytes, scriptFile = true)))

    fun readTxtFile(path: String): String = readFile(path)?.let { fileText(it) }.orEmpty()

    fun readTxtFile(path: String, charsetName: String): String =
        readFile(path)?.let { String(it, charset(charsetName)) }.orEmpty()

    fun deleteFile(path: String): Boolean {
        rhinoContextOrNull?.ensureActive()
        return FileUtils.delete(scriptFile(path, true), true)
    }

    /**
     * js实现Zip压缩文件解压
     * @param zipPath 相对路径
     * @return 相对路径
     */
    fun unzipFile(zipPath: String): String {
        return unArchiveFile(zipPath)
    }

    /**
     * js实现7Zip压缩文件解压
     * @param zipPath 相对路径
     * @return 相对路径
     */
    fun un7zFile(zipPath: String): String {
        return unArchiveFile(zipPath)
    }

    /**
     * js实现Rar压缩文件解压
     * @param zipPath 相对路径
     * @return 相对路径
     */
    fun unrarFile(zipPath: String): String {
        return unArchiveFile(zipPath)
    }

    /**
     * js实现压缩文件解压
     * @param zipPath 相对路径
     * @return 相对路径
     */
    fun unArchiveFile(zipPath: String): String {
        if (zipPath.isEmpty()) return ""
        return ArchiveUtils.unpackScript(getFile(zipPath)) { rhinoContextOrNull?.ensureActive() }
    }

    /**
     * js实现文件夹内所有文本文件读取
     * @param path 文件夹相对路径
     * @return 所有文件字符串换行连接
     */
    fun getTxtInFolder(path: String): String {
        if (path.isEmpty()) return ""
        val folder = scriptFile(path, true)
        val files = folder.listFiles() ?: return ""
        val contents = files.joinToString("\n") {
            rhinoContextOrNull?.ensureActive()
            val file = scriptFile("$path/${it.name}", true)
            require(file.isFile && file == it)
            fileText(file.readBytes())
        }
        rhinoContextOrNull?.ensureActive()
        // Only consume files we read. Never recursively delete a new arrival.
        for (file in files) file.delete()
        folder.delete()
        return contents
    }

    fun getZipStringContent(url: String, path: String) = archiveText(url, path)
    fun getZipStringContent(url: String, path: String, charsetName: String) = archiveText(url, path, charsetName)
    fun getRarStringContent(url: String, path: String) = archiveText(url, path)
    fun getRarStringContent(url: String, path: String, charsetName: String) = archiveText(url, path, charsetName)
    fun get7zStringContent(url: String, path: String) = archiveText(url, path)
    fun get7zStringContent(url: String, path: String, charsetName: String) = archiveText(url, path, charsetName)

    fun getZipByteArrayContent(url: String, path: String) = archiveBytes(url, path)
    fun getRarByteArrayContent(url: String, path: String) = archiveBytes(url, path)
    fun get7zByteArrayContent(url: String, path: String) = archiveBytes(url, path)

    private fun archiveText(url: String, path: String, charsetName: String? = null): String {
        val data = archiveBytes(url, path) ?: return ""
        return String(data, Charset.forName(charsetName ?: EncodingDetect.getEncode(data)))
    }

    private fun archiveBytes(url: String, path: String): ByteArray? {
        val bytes = if (url.isAbsUrl()) {
            AnalyzeUrl(url, source = getSource(), coroutineContext = context).getByteArray()
        } else {
            decodeScriptHex(url) ?: return null
        }
        return NativeCore.archiveContent(bytes, path) { rhinoContextOrNull?.ensureActive() }
    }

//******************文件操作************************//

    /**
     * 解析字体Base64数据,返回字体解析类
     */
    @Deprecated(
        "Deprecated",
        ReplaceWith("queryTTF(data)")
    )
    fun queryBase64TTF(data: String?): QueryTTF? {
        log("queryBase64TTF(String)方法已过时,并将在未来删除；请无脑使用queryTTF(Any)替代，新方法支持传入 url、本地文件、base64、ByteArray 自动判断&自动缓存，特殊情况需禁用缓存请传入第二可选参数false:Boolean")
        return queryTTF(data)
    }

    /**
     * 返回字体解析类
     * @param data 支持url,本地文件,base64,ByteArray,自动判断,自动缓存
     * @param useCache 可选开关缓存,不传入该值默认开启缓存
     */
    @OptIn(ExperimentalStdlibApi::class)
    fun queryTTF(data: Any?, useCache: Boolean): QueryTTF? {
        try {
            var key: String? = null
            var qTTF: QueryTTF?
            when (data) {
                is String -> {
                    if (useCache) {
                        key = MessageDigest.getInstance("SHA-256").digest(data.toByteArray())
                            .toHexString()
                        qTTF = AppCacheManager.getQueryTTF(key)
                        if (qTTF != null) return qTTF
                    }
                    val font: ByteArray? = when {
                        data.isAbsUrl() -> AnalyzeUrl(
                            data,
                            source = getSource(),
                            coroutineContext = context
                        ).getByteArray()

                        else -> base64DecodeToByteArray(data)
                    }
                    font ?: return null
                    qTTF = QueryTTF(font)
                }

                is ByteArray -> {
                    if (useCache) {
                        key = MessageDigest.getInstance("SHA-256").digest(data).toHexString()
                        qTTF = AppCacheManager.getQueryTTF(key)
                        if (qTTF != null) return qTTF
                    }
                    qTTF = QueryTTF(data)
                }

                else -> return null
            }
            if (key != null) AppCacheManager.put(key, qTTF)
            return qTTF
        } catch (e: Exception) {
            AppLog.put("[queryTTF] 获取字体处理类出错", e)
            throw e
        }
    }

    fun queryTTF(data: Any?): QueryTTF? {
        return queryTTF(data, true)
    }

    /**
     * @param text 包含错误字体的内容
     * @param errorQueryTTF 错误的字体
     * @param correctQueryTTF 正确的字体
     * @param filter 删除 errorQueryTTF 中不存在的字符
     */
    fun replaceFont(
        text: String,
        errorQueryTTF: QueryTTF?,
        correctQueryTTF: QueryTTF?,
        filter: Boolean
    ): String {
        if (errorQueryTTF == null || correctQueryTTF == null) return text
        val remapped = NativeCore.replaceFont(text.toCharArray(), filter, correctQueryTTF.getUnicodeByGlyf(null)) { code ->
            val glyph = if (errorQueryTTF.getGlyfIdByUnicode(code) == 0) null else errorQueryTTF.getGlyfByUnicode(code)
            if (glyph == null) -1 else correctQueryTTF.getUnicodeByGlyf(glyph).also { require(it >= 0) }
        }
        return requireNotNull(remapped).concatToString()
    }

    /**
     * @param text 包含错误字体的内容
     * @param errorQueryTTF 错误的字体
     * @param correctQueryTTF 正确的字体
     */
    fun replaceFont(
        text: String,
        errorQueryTTF: QueryTTF?,
        correctQueryTTF: QueryTTF?
    ): String {
        return replaceFont(text, errorQueryTTF, correctQueryTTF, false)
    }


    /**
     * 章节数转数字
     */
    fun toNumChapter(s: String?): String? {
        s ?: return null
        return checkNotNull(NativeCore.scriptChapter(
            s.toCharArray(), AppPattern.unicodeSpaces, AppPattern.extraBreaks
        )).ifEmpty { s }
    }


    fun toURL(urlStr: String): JsURL {
        return JsURL(urlStr)
    }

    fun toURL(url: String, baseUrl: String? = null): JsURL {
        return JsURL(url, baseUrl)
    }

    /**
     * 弹窗提示
     */
    fun toast(msg: Any?) {
        rhinoContext.ensureActive()
        appCtx.toastOnUi("${getSource()?.getTag()}: ${msg.toString()}")
    }

    /**
     * 弹窗提示 停留时间较长
     */
    fun longToast(msg: Any?) {
        rhinoContext.ensureActive()
        appCtx.longToastOnUi("${getSource()?.getTag()}: ${msg.toString()}")
    }

    /**
     * 输出调试日志
     */
    fun log(msg: Any?): Any? {
        rhinoContextOrNull?.ensureActive()
        getSource()?.let {
            Debug.log(it.getKey(), msg.toString())
        } ?: Debug.log(msg.toString())
        AppLog.putDebug("${getSource()?.getTag() ?: "源"}调试输出: $msg")
        return msg
    }

    /**
     * 输出对象类型
     */
    fun logType(any: Any?) {
        if (any == null) {
            log("null")
        } else {
            log(any.javaClass.name)
        }
    }

    /**
     * 生成UUID
     */
    fun randomUUID(): String {
        return UUID.randomUUID().toString()
    }

    fun androidId(): String {
        val scopeKey = getSource()?.getKey() ?: "default"
        return MD5Utils.md5Encode16("${AppConst.androidId}:$scopeKey")
    }

    fun openUrl(url: String) {
        openUrl(url, null)
    }

    // 新增 mimeType 参数，默认为 null（保持兼容性）
    fun openUrl(url: String, mimeType: String? = null) {
        require(url.length < 64 * 1024) { "openUrl parameter url too long" }
        rhinoContext.ensureActive()
        val source = getSource() ?: throw NoStackTraceException("openUrl source cannot be null")
        appCtx.startActivity<OpenUrlConfirmActivity> {
            putExtra("uri", url)
            putExtra("mimeType", mimeType)
            putExtra("sourceOrigin", source.getKey())
            putExtra("sourceName", source.getTag())
            putExtra("sourceType", source.getSourceType())
        }
    }

}
