package com.farfarfun.funread.web

import com.farfarfun.funread.appCtx
import android.graphics.Bitmap
import androidx.annotation.Keep
import com.farfarfun.funread.api.webRead
import com.farfarfun.funread.api.webSocketRequest
import com.farfarfun.funread.api.webWrite
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.printOnDebug
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import java.io.FileNotFoundException
import kotlinx.coroutines.CancellationException
import java.io.OutputStream
import java.util.concurrent.ConcurrentHashMap

internal interface WebListener {
    fun start(): Int
    fun stop()
}

@Keep
internal class LanServer(private val port: Int, private val sockets: Boolean) : WebListener {
    private val scope = CoroutineScope(SupervisorJob() + IO)
    private val requests = ConcurrentHashMap<Long, Job>()
    private var bound = 0

    @Synchronized
    override fun start(): Int {
        if (bound == 0) bound = NativeCore.lanStart(port, sockets, appCtx.cacheDir.absolutePath, this)
        return bound
    }

    @Synchronized
    override fun stop() {
        if (bound == 0) return
        NativeCore.lanStop(bound)
        bound = 0
    }

    fun cancel(id: Long) {
        requests.remove(id)?.cancel()
    }

    fun request(id: Long, method: String, path: String, fields: String, data: ByteArray, file: String?) {
        val job = scope.launch(start = CoroutineStart.LAZY) {
            val output = Reply(id)
            try {
                if (method == "WS") {
                    val writer = IO.limitedParallelism(1)
                    webSocketRequest(path, data.decodeToString()) { text, reason ->
                        launch(writer) {
                            if (text != null) output.send(0, text.toByteArray())
                            if (reason != null) output.send(1000, reason.toByteArray())
                        }
                    }
                } else if (method == "ASSET") {
                    appCtx.assets.open("web/$path").use {
                        output.begin(200, "")
                        it.copyTo(output, 64 * 1024)
                    }
                } else {
                    val query = GSON.fromJsonObject<Map<String, List<String>>>(fields).getOrThrow()
                    val result = checkNotNull(when (method) {
                        "GET" -> webRead(path, query)
                        "POST" -> webWrite(path, data.decodeToString().trim().ifEmpty { null }, query, file)
                        else -> null
                    })
                    val bitmap = result.data as? Bitmap
                    if (bitmap != null) {
                        output.begin(200, "image/png")
                        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output))
                    } else {
                        output.begin(200, "application/json; charset=utf-8")
                        output.bufferedWriter().use { GSON.toJson(result, it) }
                    }
                }
            } catch (error: Exception) {
                ensureActive()
                if (method == "WS") {
                    error.printOnDebug()
                    output.send(1000, "Search finish".toByteArray())
                } else when (error) {
                    is FileNotFoundException -> output.error(404, "Not Found")
                    is SecurityException -> output.error(403, error.localizedMessage ?: "Forbidden")
                    else -> {
                        error.printOnDebug()
                        output.error(500, error.localizedMessage ?: "Internal Server Error")
                    }
                }
            }
        }
        requests[id] = job
        job.invokeOnCompletion {
            requests.remove(id)
            NativeCore.lanReply(id, 0, null)
        }
        job.start()
    }

    private class Reply(private val id: Long) : OutputStream() {
        private var started = false

        fun send(code: Int, bytes: ByteArray) {
            if (!NativeCore.lanReply(id, code, bytes)) throw CancellationException("Client disconnected")
        }

        fun begin(status: Int, type: String) {
            send(status, type.toByteArray())
            started = true
        }

        fun error(status: Int, message: String) {
            if (started) return send(status, byteArrayOf())
            begin(status, "text/plain; charset=utf-8")
            write(message.toByteArray())
        }

        override fun write(value: Int) = send(0, byteArrayOf(value.toByte()))

        override fun write(bytes: ByteArray, offset: Int, length: Int) {
            if (length != 0) send(0, if (offset == 0 && length == bytes.size) bytes
                else bytes.copyOfRange(offset, offset + length))
        }
    }
}
