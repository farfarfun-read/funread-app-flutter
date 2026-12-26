package com.farfarfun.funread.help.http

import com.farfarfun.funread.model.NativeCore
import okhttp3.Interceptor
import okhttp3.Response
import okhttp3.ResponseBody
import okhttp3.ResponseBody.Companion.asResponseBody
import okhttp3.internal.http.promisesBody
import okio.Buffer
import okio.ForwardingSource
import okio.buffer
import java.io.IOException
import java.util.concurrent.atomic.AtomicLong

object DecompressInterceptor : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        if (request.header("Accept-Encoding") != null || request.header("Range") != null) {
            return chain.proceed(request)
        }
        val response = chain.proceed(request.newBuilder().header("Accept-Encoding", "gzip, deflate").build())
        if (!response.promisesBody() || response.body == ResponseBody.EMPTY) return response
        val coding = response.header("Content-Encoding")?.lowercase()
        if (coding != "gzip" && coding != "deflate") return response
        return response.newBuilder()
            .removeHeader("Content-Encoding")
            .removeHeader("Content-Length")
            .body(response.body.decodeStream(coding))
            .build()
    }
}

fun ResponseBody.decompressed(): ResponseBody =
    if (contentType()?.toString() == "application/zip") decodeStream("zip") else this

internal fun ResponseBody.decodeStream(coding: String): ResponseBody {
    val input = source()
    val source = object : ForwardingSource(input) {
        // Closing the upstream during the first blocking read must also retire the new handle.
        private val handle = AtomicLong()

        private fun release() {
            val id = handle.getAndSet(-1)
            if (id > 0) NativeCore.closeDocument(id, null)
        }

        override fun close() {
            release()
            super.close()
        }

        override fun read(sink: Buffer, byteCount: Long): Long {
            require(byteCount >= 0)
            if (byteCount == 0L) return 0
            var id = handle.get()
            if (id < 0) return -1
            try {
                if (id == 0L) {
                    id = NativeCore.openResponse(input.inputStream(), coding)
                    if (id == 0L) throw IOException("无法解压 $coding")
                    if (!handle.compareAndSet(0, id)) {
                        NativeCore.closeDocument(id, null)
                        throw IOException("响应已关闭")
                    }
                }
                val chunk = NativeCore.readResponse(id, minOf(byteCount, Int.MAX_VALUE.toLong()).toInt())
                    ?: throw IOException("读取 $coding 响应失败")
                if (chunk.isEmpty()) {
                    release()
                    return -1
                }
                sink.write(chunk)
                return chunk.size.toLong()
            } catch (error: Throwable) {
                release()
                runCatching { input.close() }.exceptionOrNull()?.let(error::addSuppressed)
                throw error
            }
        }
    }
    return source.buffer().asResponseBody(if (coding == "zip") null else contentType(), -1)
}
