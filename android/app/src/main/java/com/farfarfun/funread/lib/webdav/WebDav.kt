package com.farfarfun.funread.lib.webdav

import android.annotation.SuppressLint
import android.net.Uri
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.http.newCallResponse
import com.farfarfun.funread.help.http.strictOkHttpClient
import com.farfarfun.funread.help.http.text
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.toRequestBody
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import com.farfarfun.funread.model.NativeCore
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.RequestBody
import org.json.JSONArray
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.jsoup.Jsoup
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.net.MalformedURLException
import java.net.URL
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit

@Suppress("unused", "MemberVisibilityCanBePrivate")
open class WebDav(
    val path: String,
    val authorization: Authorization
) {
    companion object {

        @SuppressLint("DateTimeFormatter")
        private val dateTimeFormatter = DateTimeFormatter.RFC_1123_DATE_TIME

        private const val DIR = """<?xml version="1.0"?>
            <a:propfind xmlns:a="DAV:"><a:prop>
            <a:displayname/><a:resourcetype/><a:getcontentlength/><a:creationdate/><a:getlastmodified/>
            </a:prop></a:propfind>"""
        private const val EXISTS = """<?xml version="1.0"?>
            <propfind xmlns="DAV:"><prop><resourcetype/></prop></propfind>"""

        private const val DEFAULT_CONTENT_TYPE = "application/octet-stream"
    }


    private val url: URL = URL(CustomUrl(path).getUrl())
    private val httpUrl = url.toString()
        .replaceFirst("davs://", "https://").replaceFirst("dav://", "http://").toHttpUrlOrNull()

    private fun sameOrigin(target: okhttp3.HttpUrl) = httpUrl != null &&
        target.host == httpUrl.host && target.port == httpUrl.port && target.scheme == httpUrl.scheme

    private val webDavClient by lazy {
        val auth = Interceptor { chain ->
            val request = chain.request().newBuilder()
            if (sameOrigin(chain.request().url)) {
                request.header(authorization.name, authorization.data)
            } else {
                request.removeHeader(authorization.name)
            }
            chain.proceed(request.build())
        }
        strictOkHttpClient.newBuilder().run {
            callTimeout(0, TimeUnit.SECONDS)
            followSslRedirects(false)
            interceptors().add(0, auth)
            addNetworkInterceptor(auth)
            build()
        }
    }

    suspend fun getWebDavFile() = properties(0).firstOrNull()

    suspend fun listFiles() = properties(1).filter { it.path != path }

    private suspend fun properties(depth: Int): List<WebDavFile> {
        val endpoint = httpUrl ?: return emptyList()
        val xml = webDavClient.newCallResponse {
            url(endpoint)
            addHeader("Depth", depth.toString())
            method("PROPFIND", DIR.toRequestBody("text/plain".toMediaType()))
        }.use {
            checkResult(it)
            it.body.text()
        }
        val data = NativeCore.appJson(NativeCore.DAV_LIST, xml.toByteArray())
            ?: throw WebDavException("WebDAV 目录格式错误")
        val entries = JSONArray(data.decodeToString())
        val base = NetworkUtils.getBaseUrl(endpoint.toString())
        return buildList {
            for (i in 0 until entries.length()) {
                val row = entries.getJSONObject(i)
                val href = row.getString("href")
                val directory = row.getBoolean("directory")
                val absolute = NetworkUtils.getAbsoluteURL(base, href)
                val target = absolute.toHttpUrlOrNull() ?: continue
                // A response href must never forward this account to a different origin.
                if (!sameOrigin(target)) continue
                val full = if (directory && !absolute.endsWith('/')) "$absolute/" else absolute
                val modified = row.getString("modified").takeIf { it.isNotEmpty() }?.let {
                    runCatching { ZonedDateTime.parse(it, dateTimeFormatter).toInstant().toEpochMilli() }.getOrNull()
                } ?: 0L
                try {
                    add(WebDavFile(full, authorization, row.getString("name"),
                        href.ifEmpty { url.file.replace("/", "") }, row.getLong("size"), directory, modified))
                } catch (e: MalformedURLException) {
                    e.printOnDebug()
                }
            }
        }
    }

    private suspend fun probe(): Int = try {
        val endpoint = httpUrl ?: throw MalformedURLException()
        webDavClient.newCallResponse {
            url(endpoint)
            addHeader("Depth", "0")
            method("PROPFIND", EXISTS.toRequestBody("application/xml".toMediaType()))
        }.use { it.code }
    } catch (e: Exception) {
        currentCoroutineContext().ensureActive()
        0
    }

    suspend fun exists() = probe() in 200..299

    // A network failure must not clear saved credentials.
    suspend fun check() = probe() != 401

    /**
     * 根据自己的URL，在远程处创建对应的文件夹
     * @return 是否创建成功
     */
    suspend fun makeAsDir(): Boolean {
        val url = httpUrl ?: return false
        //防止报错
        return kotlin.runCatching {
            if (!exists()) {
                webDavClient.newCallResponse {
                    url(url)
                    method("MKCOL", null)
                }.use {
                    checkResult(it)
                }
            }
        }.onFailure {
            currentCoroutineContext().ensureActive()
            AppLog.put("WebDav创建目录失败\n${it.localizedMessage}", it)
        }.isSuccess
    }

    /**
     * 下载到本地
     * @param savedPath       本地的完整路径，包括最后的文件名
     * @param replaceExisting 是否替换本地的同名文件
     */
    @Throws(WebDavException::class)
    suspend fun downloadTo(savedPath: String, replaceExisting: Boolean) {
        val file = File(savedPath)
        if (file.exists() && !replaceExisting) {
            return
        }
        downloadInputStream().use { byteStream ->
            FileOutputStream(file).use {
                byteStream.copyTo(it)
            }
        }
    }

    /**
     * 下载文件,返回ByteArray
     */
    @Throws(WebDavException::class)
    suspend fun download(): ByteArray {
        return downloadInputStream().use {
            it.readBytes()
        }
    }

    /**
     * 上传文件
     */
    @Throws(WebDavException::class)
    suspend fun upload(localPath: String, contentType: String = DEFAULT_CONTENT_TYPE) {
        upload(File(localPath), contentType)
    }

    suspend fun upload(file: File, contentType: String = DEFAULT_CONTENT_TYPE) = put {
        if (!file.exists()) throw WebDavException("文件不存在")
        file.asRequestBody(contentType.toMediaType())
    }

    suspend fun upload(byteArray: ByteArray, contentType: String = DEFAULT_CONTENT_TYPE) =
        put { byteArray.toRequestBody(contentType.toMediaType()) }

    suspend fun upload(uri: Uri, contentType: String = DEFAULT_CONTENT_TYPE) =
        put { uri.toRequestBody(contentType.toMediaType()) }

    private suspend fun put(body: () -> RequestBody) {
        try {
            withContext(IO) {
                val endpoint = httpUrl ?: throw WebDavException("url不能为空")
                val payload = body()
                webDavClient.newCallResponse {
                    url(endpoint)
                    put(payload)
                }.use { checkResult(it) }
            }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("WebDav上传失败\n${e.localizedMessage}", e)
            throw WebDavException("WebDav上传失败\n${e.localizedMessage}")
        }
    }

    @Throws(WebDavException::class)
    suspend fun downloadInputStream(): InputStream {
        val url = httpUrl ?: throw WebDavException("WebDav下载出错\nurl为空")
        val byteStream = webDavClient.newCallResponse {
            url(url)
        }.apply {
            checkResult(this)
        }.body.byteStream()
        return byteStream
    }

    /**
     * 移除文件/文件夹
     */
    suspend fun delete(): Boolean {
        val url = httpUrl ?: return false
        //防止报错
        return kotlin.runCatching {
            webDavClient.newCallResponse {
                url(url)
                method("DELETE", null)
            }.use {
                checkResult(it)
            }
        }.onFailure {
            currentCoroutineContext().ensureActive()
            AppLog.put("WebDav删除失败\n${it.localizedMessage}", it)
        }.isSuccess
    }

    /**
     * 检测返回结果是否正确
     */
    private fun checkResult(response: Response) {
        if (!response.isSuccessful) {
            val body = response.body.string()
            if (response.code == 401) {
                val headers = response.headers("WWW-Authenticate")
                val supportBasicAuth = headers.any {
                    it.startsWith("Basic", ignoreCase = true)
                }
                if (headers.isNotEmpty() && !supportBasicAuth) {
                    AppLog.put("服务器不支持BasicAuth认证")
                }
            }

            if (response.message.isNotBlank() || body.isBlank()) {
                throw WebDavException("${url}\n${response.code}:${response.message}", response.code)
            }
            val document = Jsoup.parse(body)
            val exception = document.getElementsByTag("s:exception").firstOrNull()?.text()
            val message = document.getElementsByTag("s:message").firstOrNull()?.text()
            if (exception == "ObjectNotFound") {
                throw ObjectNotFoundException(
                    message ?: "$path doesn't exist. code:${response.code}", response.code
                )
            }
            throw WebDavException(message ?: "未知错误 code:${response.code}", response.code)
        }
    }

}
