package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.web.WebSocketServer
import android.util.Base64
import fi.iki.elonen.NanoWSD
import fi.iki.elonen.NanoWSD.WebSocketFrame
import fi.iki.elonen.NanoWSD.WebSocketFrame.OpCode
import okio.buffer
import okio.source
import org.junit.Assert.assertEquals
import java.net.Socket
import java.security.SecureRandom

internal fun offlineSockets(): String = buildString {
    val server = WebSocketServer(0)
    val random = SecureRandom()
    fun bytes(n: Int) = ByteArray(n).also { random.nextBytes(it) }
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val empty = context.getString(R.string.cannot_empty)

    fun exchange(path: String, payload: String, expected: String?) {
        val origin = if (expected == null) "https://remote.invalid" else "http://localhost:1122"
        Socket("127.0.0.1", server.listeningPort).use { socket ->
            socket.soTimeout = 10000
            val input = socket.getInputStream().source().buffer()
            val output = socket.getOutputStream()
            val key = Base64.encodeToString(bytes(16), Base64.NO_WRAP)
            val headers = listOf(
                "GET /$path HTTP/1.1", "Host: 127.0.0.1:${server.listeningPort}", "Origin: $origin",
                "Connection: Upgrade", "Upgrade: websocket", "Sec-WebSocket-Version: 13",
                "Sec-WebSocket-Key: $key", "", ""
            )
            output.write(headers.joinToString("\r\n").toByteArray())
            val status = input.readUtf8Line()
            if (expected == null) {
                check(status == null || !status.contains(" 101 ")) { "Unexpected connection to $path" }
                appendLine("WS $path rejected")
                return
            }
            check(status?.contains(" 101 ") == true) { "$path $status" }
            val response = generateSequence { input.readUtf8LineStrict().takeIf { it.isNotEmpty() } }
                .associate { it.substringBefore(':').lowercase() to it.substringAfter(':').trim() }
            assertEquals(NanoWSD.makeAcceptKey(key), response["sec-websocket-accept"])
            val stream = input.inputStream()
            fun read(code: OpCode): WebSocketFrame {
                val frame = WebSocketFrame.read(stream)
                assertEquals("$path $payload", code, frame.opCode)
                check(frame.isFin && !frame.isMasked)
                return frame
            }
            // v1.3.1 can close while processing a late pong. Answer the opening ping first.
            assertEquals("ping", read(OpCode.Ping).textPayload)
            WebSocketFrame(OpCode.Pong, true, "ping", bytes(4)).write(output)
            WebSocketFrame(OpCode.Text, true, payload, bytes(4)).write(output)
            val message = read(OpCode.Text).textPayload
            assertEquals(expected, message)
            val close = read(OpCode.Close) as WebSocketFrame.CloseFrame
            val reason = if (path == "searchBook") "Search finish" else "调试结束"
            assertEquals(WebSocketFrame.CloseCode.NormalClosure, close.closeCode)
            assertEquals(reason, close.closeReason)
            WebSocketFrame(OpCode.Close, true, close.binaryPayload, bytes(4)).write(output)
            assertEquals(-1, stream.read())
            appendLine("WS $path ping [$message] 1000 $reason")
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
    }
}
