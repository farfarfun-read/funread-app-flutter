package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.web.WebSocketServer
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.junit.Assert.assertEquals
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

internal fun offlineSockets(): String = buildString {
    val server = WebSocketServer(0)
    val client = OkHttpClient()
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val empty = context.getString(R.string.cannot_empty)

    fun exchange(path: String, payload: String, expected: String?) {
        val origin = if (expected == null) "https://remote.invalid" else "http://localhost:1122"
        val request = Request.Builder().header("Origin", origin)
            .url("ws://127.0.0.1:${server.listeningPort}/$path").build()
        val done = CountDownLatch(1)
        val messages = mutableListOf<String>()
        var opened = false
        var close = ""
        var failed: Throwable? = null
        val socket = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                opened = true
                webSocket.send(payload)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                messages.add(text)
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                close = "$code $reason"
                webSocket.close(code, reason)
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                done.countDown()
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                failed = t
                done.countDown()
            }
        })
        try {
            check(done.await(10, TimeUnit.SECONDS)) { "Timeout $path $origin $messages" }
            if (expected == null) {
                check(failed != null && !opened && messages.isEmpty()) { "Unexpected connection to $path" }
                appendLine("WS $path rejected")
            } else {
                if (close.isEmpty()) throw AssertionError("No close frame for $path $payload after $messages", failed)
                if (failed != null) throw AssertionError("Close handshake failed for $path $payload", failed)
                assertEquals(listOf(expected), messages)
                val reason = if (path == "searchBook") "Search finish" else "调试结束"
                assertEquals("1000 $reason", close)
                appendLine("WS $path $messages $close")
            }
        } finally {
            if (done.count != 0L) socket.cancel()
        }
    }

    server.start()
    try {
        for (path in listOf("searchBook", "bookSourceDebug", "rssSourceDebug")) {
            exchange(path, "not JSON", "数据必须为Json格式")
            exchange(path, "{}", empty)
            exchange(path, "{}", null)
        }
    } finally {
        server.stop()
        WebService.stop(context)
        client.connectionPool.evictAll()
        client.dispatcher.executorService.shutdown()
    }
}
