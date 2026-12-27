package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.data.entities.rule.SearchRule
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.service.WebService
import android.util.Base64
import fi.iki.elonen.NanoHTTPD
import fi.iki.elonen.NanoWSD
import fi.iki.elonen.NanoWSD.WebSocketFrame
import fi.iki.elonen.NanoWSD.WebSocketFrame.OpCode
import okio.buffer
import okio.source
import org.junit.Assert.assertEquals
import org.json.JSONArray
import java.net.Socket
import java.security.SecureRandom
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private class LateDebugFrame(path: String) : AssertionError("Unexpected text frame after $path close")

internal fun offlineSockets(debugRounds: Int = 1, reference: Boolean = false): String = buildString {
    val server = FixtureListener(sockets = true)
    val random = SecureRandom()
    fun bytes(n: Int) = ByteArray(n).also { random.nextBytes(it) }
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val empty = context.getString(R.string.cannot_empty)

    fun exchange(path: String, payload: String, expected: String?, beforeCancel: (() -> Unit)? = null,
                 normalize: (List<String>) -> String = { it.single() }) {
        val origin = if (expected == null) "https://remote.invalid" else "http://localhost:1122"
        Socket("127.0.0.1", server.listeningPort).use { socket ->
            socket.soTimeout = 10000
            val input = socket.getInputStream().source().buffer()
            // Frame.write emits the opcode, lengths, mask and payload in separate writes.
            val output = socket.getOutputStream().buffered()
            val key = Base64.encodeToString(bytes(16), Base64.NO_WRAP)
            val headers = listOf(
                "GET /$path HTTP/1.1", "Host: 127.0.0.1:${server.listeningPort}", "Origin: $origin",
                "Connection: Upgrade", "Upgrade: websocket", "Sec-WebSocket-Version: 13",
                "Sec-WebSocket-Key: $key", "", ""
            )
            output.write(headers.joinToString("\r\n").toByteArray())
            output.flush()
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
            fun read(): WebSocketFrame {
                val frame = WebSocketFrame.read(stream)
                check(frame.isFin && !frame.isMasked)
                return frame
            }
            // v1.3.1 can close while processing a late pong. Answer the opening ping first.
            val ping = read()
            assertEquals(OpCode.Ping, ping.opCode)
            assertEquals("ping", ping.textPayload)
            WebSocketFrame(OpCode.Pong, true, "ping", bytes(4)).write(output)
            output.flush()
            WebSocketFrame(OpCode.Text, true, payload, bytes(4)).write(output)
            output.flush()
            if (beforeCancel != null) {
                beforeCancel()
                val cancel = byteArrayOf(3, -24) + "cancel".toByteArray()
                WebSocketFrame(OpCode.Close, true, cancel, bytes(4)).write(output)
                output.flush()
            }
            val frames = mutableListOf<String>()
            var frame = read()
            while (frame.opCode == OpCode.Text) {
                check(frames.size < 100)
                frames.add(frame.textPayload)
                frame = read()
            }
            assertEquals("$path $payload", OpCode.Close, frame.opCode)
            val close = frame as WebSocketFrame.CloseFrame
            val reason = when {
                beforeCancel != null -> "cancel"
                path == "searchBook" -> "Search finish"
                else -> "调试结束"
            }
            assertEquals(WebSocketFrame.CloseCode.NormalClosure, close.closeCode)
            assertEquals(reason, close.closeReason)
            if (beforeCancel == null) {
                WebSocketFrame(OpCode.Close, true, close.binaryPayload, bytes(4)).write(output)
                output.flush()
            } else {
                socket.shutdownOutput()
            }
            val trailing = stream.read()
            if (trailing == 0x81 && path == "rssSourceDebug" && beforeCancel == null) throw LateDebugFrame(path)
            assertEquals("Unexpected frame after $path close: $payload", -1, trailing)
            val message = normalize(frames)
            assertEquals(expected, message)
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
        val pending = ConcurrentHashMap<String, Pair<CountDownLatch, CountDownLatch>>()
        val fixture = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession): Response {
                val term = session.uri.substringAfterLast('/')
                pending[term]?.let { (received, release) ->
                    received.countDown()
                    check(release.await(20, TimeUnit.SECONDS))
                }
                if (term == "content") return newFixedLengthResponse(
                    Response.Status.OK, "text/html; charset=utf-8", "<main><p>正文 雪😀</p></main>")
                if (term == "rss") return newFixedLengthResponse("<html><body>No articles</body></html>")
                return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8",
                    """<article><b>$term 雪😀</b><i>作者：甲</i><a href="/book/$term">读</a></article>""")
            }
        }
        fixture.start()
        val base = "http://127.0.0.1:${fixture.listeningPort}"
        val source = BookSource(bookSourceUrl = base, bookSourceName = "WS Fixture",
            searchUrl = "$base/search/{{key}}",
            ruleContent = ContentRule(content = "@CSS:main@html"),
            ruleSearch = SearchRule(bookList = "@CSS:article", name = "@CSS:b@text",
                author = "@CSS:i@text", bookUrl = "@CSS:a@href"))
        val feed = RssSource(sourceUrl = "$base/rss", sourceName = "WS Feed", ruleArticles = "@CSS:article",
            ruleTitle = "@CSS:b@text", ruleLink = "@CSS:a@href")
        val preferences = context.defaultSharedPreferences
        val previous = preferences.getString("searchScope", null)
        try {
            appDb.bookSourceDao.insert(source)
            appDb.rssSourceDao.insert(feed)
            AppConfig.searchScope = "${source.bookSourceName}::$base"
            fun search(term: String) {
                exchange("searchBook", """{"key":"$term"}""", "$term 雪😀 甲 WS Fixture /book/$term") { text ->
                    val rows = JSONArray(text.single())
                    assertEquals(1, rows.length())
                    val row = rows.getJSONObject(0)
                    assertEquals(base, row.getString("origin"))
                    val url = row.getString("bookUrl")
                    assertEquals("$base/book/$term", url)
                    val saved = checkNotNull(appDb.searchBookDao.getSearchBook(url))
                    assertEquals(row.getString("name"), saved.name)
                    assertEquals(row.getString("author"), saved.author)
                    listOf(saved.name, saved.author, row.getString("originName"), url.removePrefix(base))
                        .joinToString(" ")
                }
            }
            fun cancel(path: String, command: String, term: String) {
                val received = CountDownLatch(1)
                val release = CountDownLatch(1)
                pending[term] = received to release
                try {
                    exchange(path, command, "cancelled", beforeCancel = {
                        check(received.await(10, TimeUnit.SECONDS)) { "No fixture request for $path" }
                        // A second connection must finish before the first HTTP response is released.
                        search("parallel")
                    }) { frames ->
                        if (path == "searchBook") check(frames.isEmpty())
                        else check(frames.none { "解析完成" in it })
                        "cancelled"
                    }
                } finally {
                    pending.remove(term)
                    release.countDown()
                }
            }
            search("spring")
            cancel("searchBook", """{"key":"blocked"}""", "blocked")
            search("winter")
            check(appDb.searchBookDao.getSearchBook("$base/book/blocked") == null)
            val content = """{"tag":"$base","key":"--$base/content"}"""
            val rss = """{"tag":"$base/rss"}"""
            // Compare milestones, excluding timestamps and ports.
            fun debug(path: String, command: String, start: String, end: String) {
                // v1.3.1 dispatches RSS log frames and the close frame on separate jobs.
                for (attempt in 1..5) {
                    try {
                        exchange(path, command, "$start → $end") { frames ->
                            check(frames.any { start in it } && frames.any { end in it }) { "$path $frames" }
                            check(frames.none { "<main>" in it || "<html>" in it })
                            "$start → $end"
                        }
                        return
                    } catch (error: LateDebugFrame) {
                        if (!reference || attempt == 5) throw error
                        InstrumentationRegistry.getInstrumentation().sendStatus(2, android.os.Bundle().apply {
                            putString(android.app.Instrumentation.REPORT_KEY_STREAMRESULT,
                                "\nv1.3.1 RSS attempt $attempt failed: $error\n")
                        })
                        Thread.sleep(150L * attempt)
                    }
                }
            }
            cancel("bookSourceDebug", content, "content")
            debug("bookSourceDebug", content, "开始解析正文页", "正文页解析完成")
            cancel("rssSourceDebug", rss, "rss")
            debug("rssSourceDebug", rss, "开始解析", "解析完成")
            for (round in 1 until debugRounds) {
                debug("bookSourceDebug", content, "开始解析正文页", "正文页解析完成")
                debug("rssSourceDebug", rss, "开始解析", "解析完成")
            }
        } finally {
            fixture.stop()
            preferences.edit().putString("searchScope", previous).commit()
            appDb.bookSourceDao.delete(source)
            appDb.rssSourceDao.delete(feed)
            for (term in listOf("spring", "winter", "parallel", "blocked")) {
                appDb.searchBookDao.getSearchBook("$base/book/$term")?.let { appDb.searchBookDao.delete(it) }
            }
        }
    } finally {
        server.stop()
        WebService.stop(context)
    }
}
