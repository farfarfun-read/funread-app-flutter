package com.farfarfun.funread.lib.cronet

import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.http.CookieManager
import com.farfarfun.funread.help.http.CookieManager.cookieJarHeader
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.DebugLog
import com.farfarfun.funread.utils.asIOException
import kotlinx.coroutines.delay
import okhttp3.Call
import okhttp3.Headers
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody
import okhttp3.ResponseBody.Companion.asResponseBody
import okio.Buffer
import okio.Source
import okio.Timeout
import okio.buffer
import org.chromium.net.CronetException
import org.chromium.net.UrlRequest
import org.chromium.net.UrlResponseInfo
import java.io.IOException
import java.net.ProtocolException
import java.nio.ByteBuffer
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit

internal fun redirectRequest(request: Request, location: String, get: Boolean): Request {
    val builder = request.newBuilder().url(location)
    val origin = request.url
    val next = builder.build().url
    if (origin.scheme != next.scheme || origin.host != next.host || origin.port != next.port) {
        builder.removeHeader("Authorization").removeHeader("Cookie").removeHeader("Host")
    }
    if (get) {
        builder.get().removeHeader("Transfer-Encoding").removeHeader("Content-Length").removeHeader("Content-Type")
    } else if (request.body?.isOneShot() == true) {
        throw IOException("Cannot replay a one-shot upload")
    }
    return builder.build()
}

internal class CronetCallback(original: Request, private val call: Call, timeout: Int) : UrlRequest.Callback() {
    private val cookies = original.header(cookieJarHeader) != null
    private var current = original.newBuilder().removeHeader(cookieJarHeader).build()
    private var redirects = 0
    private var prior: Response? = null
    private var pending: Request? = null
    private val response = CompletableFuture<Response>()
    private val reads = ArrayBlockingQueue<Result<ByteBuffer?>>(2)
    private val timeoutMillis = if (timeout == 0) Int.MAX_VALUE.toLong() else timeout.toLong()
    @Volatile private var active: UrlRequest? = null
    @Volatile private var stopped = false
    private var monitor: Coroutine<*>? = null

    private fun start() {
        val request = buildRequest(current, this)
        active = request
        if (stopped || call.isCanceled()) throw IOException("Canceled")
        request.start()
    }

    fun execute(): Response {
        try {
            start()
            monitor = Coroutine.async {
                while (!stopped && !call.isCanceled()) delay(1000)
                if (!stopped) active?.cancel()
            }
            val nanos = call.timeout().timeoutNanos()
            return if (nanos > 0) response.get(nanos, TimeUnit.NANOSECONDS) else response.get()
        } catch (e: Exception) {
            close()
            if (e is InterruptedException) Thread.currentThread().interrupt()
            val cause = if (e is ExecutionException) e.cause ?: e else e
            throw cause as? IOException ?: cause.asIOException()
        }
    }

    private fun close() {
        stopped = true
        monitor?.cancel()
        active?.cancel()
    }

    private fun fail(error: IOException) {
        stopped = true
        monitor?.cancel()
        if (!response.completeExceptionally(error)) reads.offer(Result.failure(error))
    }

    override fun onRedirectReceived(request: UrlRequest, info: UrlResponseInfo, newLocationUrl: String) {
        try {
            if (call.isCanceled()) throw IOException("Canceled")
            if (++redirects > 20 || !okHttpClient.followRedirects) throw ProtocolException("Too many redirect")
            val (reply, get) = reply(info, null)
            val next = redirectRequest(current, newLocationUrl, get)
            if (current.isHttps != next.isHttps && !okHttpClient.followSslRedirects) {
                throw ProtocolException("Redirect across protocols")
            }
            prior = reply
            pending = if (cookies) CookieManager.loadRequest(next) else next
        } catch (e: Exception) {
            fail(e.asIOException())
        } finally {
            request.cancel()
        }
    }

    override fun onCanceled(request: UrlRequest?, info: UrlResponseInfo?) {
        val next = pending
        pending = null
        if (stopped) {
            reads.offer(Result.failure(IOException("Canceled")))
            return
        }
        if (next == null || call.isCanceled()) return fail(IOException("Cronet Request Canceled"))
        current = next
        try {
            start()
        } catch (e: Exception) {
            fail(e.asIOException())
        }
    }

    @Suppress("DEPRECATION")
    private fun reply(info: UrlResponseInfo, source: Source?): Pair<Response, Boolean> {
        val headers = Headers.Builder()
        for ((name, value) in info.allHeadersAsList) {
            try {
                headers.add(name, value)
            } catch (_: IllegalArgumentException) {
                DebugLog.w(javaClass.name, "Invalid HTTP header: $name")
            }
        }
        val raw = headers.build()
        val length = raw["Content-Length"].orEmpty()
        val code = info.httpStatusCode
        val policy = NativeCore.cronetResponse(info.negotiatedProtocol.orEmpty(),
            raw.values("Content-Encoding").joinToString(","), length, code, current.method)
            ?: throw ProtocolException("HTTP $code had non-zero Content-Length: $length")
        val protocol = when (policy[0]) {
            4L -> Protocol.QUIC
            3L -> Protocol.SPDY_3
            2L -> Protocol.HTTP_2
            1L -> Protocol.HTTP_1_1
            else -> Protocol.HTTP_1_0
        }
        if (policy[2] != 0L) headers.removeAll("Content-Encoding").removeAll("Content-Length")
        val type = (raw["Content-Type"] ?: "text/plain; charset=\"utf-8\"").toMediaTypeOrNull()
        val reply = Response.Builder().request(current.newBuilder().url(info.url).build())
            .receivedResponseAtMillis(System.currentTimeMillis()).protocol(protocol)
            .code(code).message(info.httpStatusText).headers(headers.build()).priorResponse(prior)
            .body(source?.buffer()?.asResponseBody(type, policy[1]) ?: ResponseBody.EMPTY).build()
        if (cookies) CookieManager.saveResponse(reply)
        return reply to (policy[3] != 0L)
    }

    override fun onResponseStarted(request: UrlRequest, info: UrlResponseInfo) {
        try {
            response.complete(reply(info, Body(request)).first)
        } catch (e: Exception) {
            fail(e.asIOException())
            request.cancel()
        }
    }

    override fun onReadCompleted(request: UrlRequest, info: UrlResponseInfo, byteBuffer: ByteBuffer) {
        reads.add(Result.success(byteBuffer))
    }

    override fun onSucceeded(request: UrlRequest, info: UrlResponseInfo) {
        stopped = true
        monitor?.cancel()
        reads.add(Result.success(null))
    }

    override fun onFailed(request: UrlRequest, info: UrlResponseInfo?, error: CronetException) {
        fail(error.asIOException())
    }

    private inner class Body(private val request: UrlRequest) : Source {
        private val buffer = ByteBuffer.allocateDirect(BUFFER_SIZE)
        private var closed = false
        private var done = false

        override fun read(sink: Buffer, byteCount: Long): Long {
            require(byteCount >= 0)
            check(!closed) { "closed" }
            if (byteCount == 0L) return 0
            if (done) return -1
            if (call.isCanceled()) throw IOException("Canceled")
            buffer.clear()
            buffer.limit(minOf(byteCount, buffer.capacity().toLong()).toInt())
            if (!stopped) request.read(buffer)
            val result = reads.poll(timeoutMillis, TimeUnit.MILLISECONDS) ?: run {
                close()
                throw IOException("Cronet request body read timeout after $timeoutMillis ms")
            }
            val read = result.getOrThrow()
            if (read == null) {
                done = true
                return -1
            }
            read.flip()
            return sink.write(read).toLong()
        }

        override fun timeout(): Timeout = call.timeout()

        override fun close() {
            if (closed) return
            closed = true
            if (!done) this@CronetCallback.close()
        }
    }
}
