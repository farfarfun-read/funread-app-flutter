@file:Keep
@file:Suppress("DEPRECATION")

package com.farfarfun.funread.lib.cronet

import com.farfarfun.funread.appCtx
import androidx.annotation.Keep
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.utils.DebugLog
import com.farfarfun.funread.utils.externalCache
import okhttp3.Request
import org.chromium.net.CronetEngine.Builder.HTTP_CACHE_DISK
import org.chromium.net.ExperimentalCronetEngine
import org.chromium.net.UrlRequest

internal const val BUFFER_SIZE = 32 * 1024

internal val cronetEngine: ExperimentalCronetEngine? by lazy {
    val builder = ExperimentalCronetEngine.Builder(appCtx).apply {
        setLibraryLoader(CronetLoader)
        setStoragePath(appCtx.externalCache.absolutePath)//设置缓存路径
        enableHttpCache(HTTP_CACHE_DISK, (1024 * 1024 * 50).toLong())//设置50M的磁盘缓存
        enableQuic(true)//设置支持http/3
        enableHttp2(true)  //设置支持http/2
        enablePublicKeyPinningBypassForLocalTrustAnchors(true)
        enableBrotli(true)//Brotli压缩
        setExperimentalOptions("""{"UseDnsHttpsSvcb":{"enable":true,"enable_insecure":true,"use_alpn":true},"AsyncDNS":{"enable":true}}""")
    }
    try {
        val engine = builder.build()
        DebugLog.d("Cronet Version:", engine.versionString)
        return@lazy engine
    } catch (e: Throwable) {
        AppLog.put("初始化cronetEngine出错", e)
        return@lazy null
    }
}

internal fun buildRequest(request: Request, callback: UrlRequest.Callback): UrlRequest {
    val executor = okHttpClient.dispatcher.executorService
    return checkNotNull(cronetEngine).newUrlRequestBuilder(request.url.toString(), callback, executor).apply {
        setHttpMethod(request.method)
        allowDirectExecutor()
        for ((name, value) in request.headers) addHeader(name, value)
        request.body?.let { body ->
            if (request.header("Content-Type") == null) {
                addHeader("Content-Type", body.contentType()?.toString() ?: "text/plain")
            }
            setUploadDataProvider(uploadProvider(body, executor), executor)
        }
    }.build()
}
