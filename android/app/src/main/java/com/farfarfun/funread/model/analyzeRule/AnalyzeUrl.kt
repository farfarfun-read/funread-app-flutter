package com.farfarfun.funread.model.analyzeRule

import android.annotation.SuppressLint
import com.farfarfun.funread.utils.EncoderUtils
import androidx.annotation.Keep
import androidx.media3.common.MediaItem
import com.farfarfun.funread.utils.encodeScriptHex
import com.script.buildScriptBindings
import com.script.rhino.RhinoScriptEngine
import com.script.rhino.runScriptWithContext
import com.farfarfun.funread.constant.AppConst.UA_NAME
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.ConcurrentRateLimiter
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.exoplayer.ExoPlayerHelper
import com.farfarfun.funread.help.http.BackstageWebView
import com.farfarfun.funread.help.http.CookieManager
import com.farfarfun.funread.help.http.CookieManager.mergeCookies
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.help.http.StrResponse
import com.farfarfun.funread.help.http.addHeaders
import com.farfarfun.funread.help.http.get
import com.farfarfun.funread.help.http.getProxyClient
import com.farfarfun.funread.help.http.newCallResponse
import com.farfarfun.funread.help.http.newCallStrResponse
import com.farfarfun.funread.help.http.postForm
import com.farfarfun.funread.help.http.postJson
import com.farfarfun.funread.help.http.postMultipart
import com.farfarfun.funread.help.source.getShareScope
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.dataPayload
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.get
import kotlinx.coroutines.runBlocking
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.ByteArrayInputStream
import java.io.InputStream
import java.util.concurrent.TimeUnit
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.max

/**
 * Created by GKF on 2018/1/24.
 * 搜索URL规则解析
 */
@Suppress("unused", "MemberVisibilityCanBePrivate")
@Keep
@SuppressLint("DefaultLocale")
class AnalyzeUrl(
    private val mUrl: String,
    private val key: String? = null,
    private val page: Int? = null,
    private val speakText: String? = null,
    private val speakSpeed: Int? = null,
    private var baseUrl: String = "",
    private val source: BaseSource? = null,
    private val ruleData: RuleDataInterface? = null,
    private val chapter: BookChapter? = null,
    private val readTimeout: Long? = null,
    private val callTimeout: Long? = null,
    private var coroutineContext: CoroutineContext = EmptyCoroutineContext,
    headerMapF: Map<String, String>? = null,
    hasLoginHeader: Boolean = true
) : JsExtensions {

    var ruleUrl = ""
        private set
    var url: String = ""
        private set
    var type: String? = null
        private set
    val headerMap = LinkedHashMap<String, String>()
    private var body: String? = null
    private var urlNoQuery: String = ""
    private var encodedForm: String? = null
    private var encodedQuery: String? = null
    private var charset: String? = null
    private var postMethod = false
    private var proxy: String? = null
    private var retry: Int = 0
    private var useWebView: Boolean = false
    private var webJs: String? = null
    private val enabledCookieJar = source?.enabledCookieJar == true
    private val domain: String
    private var webViewDelayTime: Long = 0
    private val concurrentRateLimiter = ConcurrentRateLimiter(source)

    // 服务器ID
    var serverID: Long? = null
        private set

    init {
        coroutineContext = coroutineContext.minusKey(ContinuationInterceptor)
        baseUrl = splitOptions(baseUrl).first
        (headerMapF ?: runScriptWithContext(coroutineContext) {
            source?.getHeaderMap(hasLoginHeader)
        })?.let {
            headerMap.putAll(it)
            if (it.containsKey("proxy")) {
                proxy = it["proxy"]
                headerMap.remove("proxy")
            }
        }
        initUrl()
        domain = NetworkUtils.getSubDomain(source?.getKey() ?: url)
    }

    /**
     * 处理url
     */
    fun initUrl() {
        ruleUrl = mUrl.evaluateUrl { script, input -> evalJS(script, input).toString() }
        //替换参数
        replaceKeyPageJs()
        //处理URL
        analyzeUrl()
    }

    /**
     * 替换关键字,页数,JS
     */
    private fun replaceKeyPageJs() { //先替换内嵌规则再替换页数规则，避免内嵌规则中存在大于小于号时，规则被切错
        //js
        if (ruleUrl.contains("{{") && ruleUrl.contains("}}")) {
            val url = expandRule(ruleUrl, false) {
                val jsEval = evalJS(it) ?: ""
                when {
                    jsEval is String -> jsEval
                    jsEval is Double && jsEval % 1.0 == 0.0 -> String.format("%.0f", jsEval)
                    else -> jsEval.toString()
                }
            }
            if (url.isNotEmpty()) ruleUrl = url
        }
        //page
        if (page != null && '<' in ruleUrl) ruleUrl = resolvePage(ruleUrl, page)
    }

    /**
     * 解析Url
     */
    private fun analyzeUrl() {
        //replaceKeyPageJs已经替换掉额外内容，此处url是基础形式，可以直接切首个‘,’之前字符串。
        val (urlNoOption, urlOptionStr) = splitOptions(ruleUrl)
        url = NetworkUtils.getAbsoluteURL(baseUrl, urlNoOption)
        NetworkUtils.getBaseUrl(url)?.let {
            baseUrl = it
        }
        if (urlOptionStr != null) {
            requestOptions(urlOptionStr) {
                log("链接参数 JSON 格式不规范，请改为规范格式")
            }?.let { option ->
                if (option.method.equals("POST", true)) postMethod = true
                option.headers?.forEach { (key, value) -> headerMap[key.toString()] = value.toString() }
                option.body?.let { body = it }
                type = option.type
                charset = option.charset
                retry = option.retry
                useWebView = option.webView
                webJs = option.webJs
                option.js?.let { jsStr ->
                    evalJS(jsStr, url)?.toString()?.let {
                        url = it
                    }
                }
                serverID = option.serverID
                webViewDelayTime = option.webViewDelayTime
            }
        }
        urlNoQuery = url
        if (postMethod) {
            body?.let {
                if (headerMap["Content-Type"].isNullOrEmpty() && formFields(it)) {
                    encodedForm = encodeSourceParams(it, charset, query = false)
                }
            }
        } else {
            val pos = url.indexOf('?')
            if (pos != -1) {
                encodedQuery = encodeSourceParams(url.substring(pos + 1), charset, query = true)
                urlNoQuery = url.substring(0, pos)
            }
        }
    }

    private fun Request.Builder.sourceRequest(webView: Boolean = false) {
        addHeaders(headerMap)
        val text = this@AnalyzeUrl.body
        val contentType = headerMap["Content-Type"]
        val kind = NativeCore.requestKind(postMethod, !encodedForm.isNullOrEmpty(), text.isNullOrBlank(),
            !contentType.isNullOrBlank(), webView)
        if (postMethod) url(urlNoQuery)
        when (kind) {
            0 -> get(urlNoQuery, encodedQuery)
            1 -> postForm(encodedForm.orEmpty())
            2 -> post(checkNotNull(text).toRequestBody(checkNotNull(contentType).toMediaType()))
            3 -> postJson(checkNotNull(text))
            else -> error("无效请求类型")
        }
    }

    /**
     * 执行JS
     */
    fun evalJS(jsStr: String, result: Any? = null): Any? {
        val bindings = buildScriptBindings { bindings ->
            bindings["java"] = this
            bindings["baseUrl"] = baseUrl
            bindings["cookie"] = CookieStore
            bindings["cache"] = CacheManager
            bindings["page"] = page
            bindings["key"] = key
            bindings["speakText"] = speakText
            bindings["speakSpeed"] = speakSpeed
            bindings["book"] = ruleData as? Book
            bindings["source"] = source
            bindings["result"] = result
        }
        val sharedScope = source?.getShareScope(coroutineContext)
        val scope = if (sharedScope == null) {
            RhinoScriptEngine.getRuntimeScope(bindings)
        } else {
            bindings.apply {
                prototype = sharedScope
            }
        }
        return RhinoScriptEngine.eval(jsStr, scope, coroutineContext)
    }

    fun put(key: String, value: String): String {
        if (key == "bookName" || key == "title") {
            Debug.log("≡变量 $key 在特定情况下会被覆盖，建议使用其他键名")
        }
        chapter?.putVariable(key, value)
            ?: ruleData?.putVariable(key, value)
        return value
    }

    fun get(key: String): String {
        when (key) {
            "bookName" -> (ruleData as? Book)?.let {
                return it.name
            }

            "title" -> chapter?.let {
                return it.title
            }
        }
        return chapter?.getVariable(key)?.takeIf { it.isNotEmpty() }
            ?: ruleData?.getVariable(key)?.takeIf { it.isNotEmpty() }
            ?: ""
    }

    /**
     * 访问网站,返回StrResponse
     */
    suspend fun getStrResponseAwait(
        jsStr: String? = null,
        sourceRegex: String? = null,
        useWebView: Boolean = true,
    ): StrResponse {
        if (type != null) {
            return StrResponse(url, encodeScriptHex(getByteArrayAwait()))
        }
        concurrentRateLimiter.withLimit {
            setCookie()
            if (this.useWebView && useWebView) {
                val page = if (postMethod) {
                    getClient().newCallStrResponse(retry) { sourceRequest(webView = true) }
                } else null
                return BackstageWebView(
                    url = page?.url ?: url,
                    html = page?.body,
                    tag = source?.getKey(),
                    javaScript = webJs ?: jsStr,
                    sourceRegex = sourceRegex,
                    headerMap = headerMap,
                    delayTime = webViewDelayTime
                ).getStrResponse()
            }
            val response = getClient().newCallStrResponse(retry) { sourceRequest() }
            val xml = response.raw.body.contentType()?.toString()?.matches(AppPattern.xmlContentTypeRegex) == true
            return if (xml && response.body?.trim()?.startsWith("<?xml", true) == false) {
                StrResponse(response.raw, "<?xml version=\"1.0\"?>" + response.body)
            } else response
        }
    }

    @JvmOverloads
    fun getStrResponse(
        jsStr: String? = null,
        sourceRegex: String? = null,
        useWebView: Boolean = true,
    ): StrResponse {
        return runBlocking(coroutineContext) {
            getStrResponseAwait(jsStr, sourceRegex, useWebView)
        }
    }

    /**
     * 访问网站,返回Response
     */
    suspend fun getResponseAwait(): Response {
        concurrentRateLimiter.withLimit {
            setCookie()
            return getClient().newCallResponse(retry) { sourceRequest() }
        }
    }

    private fun getClient(): OkHttpClient {
        val client = getProxyClient(proxy)
        if (readTimeout == null && callTimeout == null) {
            return client
        }
        return client.newBuilder().run {
            if (readTimeout != null) {
                readTimeout(readTimeout, TimeUnit.MILLISECONDS)
                callTimeout(max(60 * 1000L, readTimeout * 2), TimeUnit.MILLISECONDS)
            }
            if (callTimeout != null) {
                callTimeout(callTimeout, TimeUnit.MILLISECONDS)
            }
            build()
        }
    }

    fun getResponse(): Response {
        return runBlocking(coroutineContext) {
            getResponseAwait()
        }
    }

    private fun getByteArrayIfDataUri() =
        dataPayload(urlNoQuery)?.let { EncoderUtils.base64DecodeToByteArray(it) }

    /**
     * 访问网站,返回ByteArray
     */
    suspend fun getByteArrayAwait(): ByteArray {
        getByteArrayIfDataUri()?.let {
            return it
        }
        return getResponseAwait().body.bytes()
    }

    fun getByteArray(): ByteArray {
        return runBlocking(coroutineContext) {
            getByteArrayAwait()
        }
    }

    /**
     * 访问网站,返回InputStream
     */
    suspend fun getInputStreamAwait(): InputStream {
        getByteArrayIfDataUri()?.let {
            return ByteArrayInputStream(it)
        }
        return getResponseAwait().body.byteStream()
    }

    fun getInputStream(): InputStream {
        return runBlocking(coroutineContext) {
            getInputStreamAwait()
        }
    }

    /**
     * 上传文件
     */
    suspend fun upload(fileName: String, file: Any, contentType: String): StrResponse {
        return getProxyClient(proxy).newCallStrResponse(retry) {
            url(urlNoQuery)
            val bodyMap = requireNotNull(body?.let { ruleAttributes(it, upload = true) }) { "Invalid multipart fields" }
            bodyMap.forEach { entry ->
                if (entry.value.toString() == "fileRequest") {
                    bodyMap[entry.key] = mapOf(
                        Pair("fileName", fileName),
                        Pair("file", file),
                        Pair("contentType", contentType)
                    )
                }
            }
            postMultipart(type, bodyMap)
        }
    }

    /**
     * 设置cookie 优先级
     * urlOption临时cookie > 数据库cookie
     */
    internal fun setCookie() {
        val cookie = CookieStore.getCookie(domain)
        if (cookie.isNotEmpty()) {
            mergeCookies(cookie, headerMap["Cookie"])?.let {
                headerMap.put("Cookie", it)
            }
        }
        if (enabledCookieJar) {
            headerMap[CookieManager.cookieJarHeader] = "1"
        } else {
            headerMap.remove(CookieManager.cookieJarHeader)
        }
    }

    fun getUserAgent(): String {
        return headerMap.get(UA_NAME, true) ?: AppConfig.userAgent
    }

    fun isPost(): Boolean {
        return postMethod
    }

    override fun getSource(): BaseSource? {
        return source
    }

    companion object {
        internal fun formFields(body: String): Boolean =
            NativeCore.bodyKind(body.toCharArray()).also { check(it in 0..4) } <= 1

        internal fun splitOptions(url: String): Pair<String, String?> {
            if (',' !in url) return url to null
            return splitRequestUrl(url)
        }

        fun AnalyzeUrl.getMediaItem(): MediaItem {
            setCookie()
            return ExoPlayerHelper.createMediaItem(url, headerMap)
        }

    }
}
