package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.media.ExifInterface
import android.net.Uri
import androidx.collection.LruCache
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.http.addHeaders
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.help.http.okHttpClientManga
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.utils.ImageUtils
import com.farfarfun.funread.utils.dataPayload
import com.farfarfun.funread.utils.EncoderUtils
import android.webkit.URLUtil
import com.farfarfun.funread.help.http.newCallResponseBody
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.isWifiConnect
import com.script.rhino.runScriptWithContext
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Request
import okio.ByteString.Companion.encodeUtf8
import java.io.File
import java.io.IOException

internal object Artwork {
    private const val capacity = 1000L * 1024 * 1024
    private val directory by lazy { File(appCtx.cacheDir, "images").absolutePath }
    private val failures = LruCache<String, Boolean>(512)
    private val locks = Array(64) { Mutex() }

    fun clearFailures() = failures.evictAll()

    suspend fun webImage(data: String): ByteArray =
        if (URLUtil.isValidUrl(data)) {
            okHttpClient.newCallResponseBody { url(data) }.bytes()
        } else {
            EncoderUtils.base64DecodeToByteArray(data.split(',', limit = 3)[1])
        }

    suspend fun bytes(
        path: String?, origin: String? = null, wifiOnly: Boolean = false,
        manga: Boolean = false, cache: Boolean = true
    ): ByteArray = withContext(IO) {
        val url = requireNotNull(path?.takeIf { it.isNotBlank() })
        when {
            url.isAbsUrl() -> {
                val key = listOf(manga, origin.orEmpty(), url).joinToString("\u0000").encodeUtf8().sha256().hex()
                if (!cache) return@withContext download(url, origin, wifiOnly, manga, false)
                locks[key.hashCode() and 63].withLock {
                    NativeCore.readCache(directory, key, capacity)?.let { return@withLock it }
                    val bytes = download(url, origin, wifiOnly, manga, true)
                    currentCoroutineContext().ensureActive()
                    NativeCore.writeCache(directory, key, bytes, 0, capacity, Int.MAX_VALUE)
                    bytes
                }
            }
            url.startsWith("data:") -> {
                val source = if (manga) ReadManga.bookSource else null
                val data = if (manga) {
                    AnalyzeUrl(url, source = source, coroutineContext = currentCoroutineContext()).getByteArrayAwait()
                } else {
                    requireNotNull(dataPayload(url)?.let { NativeCore.convert(it.toByteArray(), NativeCore.BASE64_ARTWORK) })
                }
                if (!manga) data else runScriptWithContext {
                    ImageUtils.decode(url, data, false, source, ReadManga.book)
                } ?: throw NoStackTraceException("漫画图片解密失败")
            }
            url.isContentScheme() || url.startsWith("file://") || url.startsWith("android.resource://") ->
                checkNotNull(appCtx.contentResolver.openInputStream(Uri.parse(url))).use { it.readBytes() }
            url.trimStart().startsWith("<svg") -> url.encodeToByteArray()
            else -> File(url).readBytes()
        }
    }

    private suspend fun download(
        url: String, origin: String?, wifiOnly: Boolean, manga: Boolean, remember: Boolean
    ): ByteArray = coroutineScope {
        if (remember && failures[url] == true) throw NoStackTraceException("跳过加载失败的图片")
        if (wifiOnly && !appCtx.isWifiConnect) throw NoStackTraceException("只在wifi加载图片")
        val source = SourceRegistry.getSource(origin)
        val book = if (manga) ReadManga.book else null
        val parsed = AnalyzeUrl(url, source = source, coroutineContext = coroutineContext)
        parsed.setCookie()
        val encoded = checkNotNull(Uri.encode(parsed.url, "@#&=*+-_.,:!?()/~'%;$"))
        val request = Request.Builder().url(encoded).apply { addHeaders(parsed.headerMap) }.build()
        val call = (if (manga) okHttpClientManga else okHttpClient).newCall(request)
        suspendCancellableCoroutine<ByteArray> { result ->
            result.invokeOnCancellation { call.cancel() }
            launch(IO) {
                result.resumeWith(runCatching {
                    call.execute().use { response ->
                        if (!response.isSuccessful) {
                            if (remember && !manga) failures.put(url, true)
                            throw IOException("HTTP ${response.code} ${response.message}")
                        }
                        val body = response.body
                        val bytes = when {
                            ImageUtils.skipDecode(source, !manga) -> body.bytes()
                            manga -> runScriptWithContext {
                                ImageUtils.decode(url, body.bytes(), false, source, book)
                            }
                            else -> runScriptWithContext {
                                ImageUtils.decode(encoded, body.byteStream(), true, source)?.use { it.readBytes() }
                            }
                        }
                        if (bytes == null || bytes.isEmpty()) {
                            if (remember && !manga) failures.put(url, true)
                            throw NoStackTraceException("封面二次解密失败")
                        }
                        bytes
                    }
                })
            }
        }
    }

    fun bitmap(data: ByteArray, width: Int = 0, height: Int = 0, fit: Boolean = false): Bitmap {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, options)
        if (options.outWidth <= 0 || options.outHeight <= 0) {
            val svg = requireNotNull(NativeCore.svgBitmap(data, null, width, height))
            return resize(svg, width, height, fit)
        }
        val orientation = if (options.outMimeType == "image/jpeg" || options.outMimeType == "image/webp") {
            runCatching { ExifInterface(data.inputStream()).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) }.getOrDefault(1)
        } else 1
        val swap = orientation in 5..8
        val plan = checkNotNull(NativeCore.artwork(
            if (swap) options.outHeight else options.outWidth, if (swap) options.outWidth else options.outHeight,
            width, height, fit))
        options.inJustDecodeBounds = false
        options.inSampleSize = plan[0]
        val image = checkNotNull(BitmapFactory.decodeByteArray(data, 0, data.size, options))
        val oriented = if (orientation in 2..8) {
            val transform = Matrix().apply {
                when (orientation) {
                    3, 4 -> setRotate(180f)
                    5, 6 -> setRotate(90f)
                    7, 8 -> setRotate(270f)
                }
                if (orientation == 2 || orientation == 4 || orientation == 5 || orientation == 7) postScale(-1f, 1f)
            }
            Bitmap.createBitmap(image, 0, 0, image.width, image.height, transform, true)
        } else image
        return crop(oriented, plan[1], plan[2])
    }

    fun resize(image: Bitmap, width: Int, height: Int, fit: Boolean = false): Bitmap {
        val plan = checkNotNull(NativeCore.artwork(image.width, image.height, width, height, fit))
        return crop(image, plan[1], plan[2])
    }

    private fun crop(image: Bitmap, width: Int, height: Int): Bitmap {
        if (image.width == width && image.height == height) return image
        val scale = maxOf(width.toFloat() / image.width, height.toFloat() / image.height)
        val matrix = Matrix().apply {
            setScale(scale, scale)
            postTranslate(((width - image.width * scale) / 2 + .5f).toInt().toFloat(),
                ((height - image.height * scale) / 2 + .5f).toInt().toFloat())
        }
        val output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        Canvas(output).drawBitmap(image, matrix, Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG))
        return output
    }
}
