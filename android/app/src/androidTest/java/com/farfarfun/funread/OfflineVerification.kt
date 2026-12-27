package com.farfarfun.funread

import android.graphics.Bitmap
import com.farfarfun.funread.api.SourceCookies
import com.farfarfun.funread.help.http.CookieStore
import android.os.SystemClock
import android.view.MotionEvent
import android.view.InputDevice
import android.view.KeyEvent
import android.webkit.WebView
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.source.SourceVerificationHelp
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.ui.association.VerificationCodeActivity
import com.farfarfun.funread.ui.browser.WebViewActivity
import com.script.rhino.runScriptWithContext
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.ByteArrayOutputStream
import java.util.concurrent.FutureTask
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.TimeUnit
import kotlin.coroutines.EmptyCoroutineContext

internal fun browserFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val source = BookSource(bookSourceName = "CI Web", bookSourceUrl = "https://ci.invalid/web")
    val requests = ConcurrentLinkedQueue<String>()
    val page = """<html><head><meta name="viewport" content="width=device-width">""" +
        """<title>CI Document</title></head><body style="padding-top: 36px; font-size: 20px"><p>雪</p>""" +
        """<script>document.querySelector('p').textContent='Changed 😀'</script></body></html>"""
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            requests.add(session.uri)
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", page)
        }
    }
    server.start()
    try {
        for (path in listOf("/open", "/default", "/dom", "/reload", "/exit")) {
            val url = "http://127.0.0.1:${server.listeningPort}$path"
            val monitor = instrumentation.addMonitor(WebViewActivity::class.java.name, null, false)
            val result = FutureTask {
                runCatching {
                    runScriptWithContext(EmptyCoroutineContext) {
                        val analyzer = AnalyzeRule(source = source)
                        when (path) {
                            "/open" -> analyzer.evalJS("java.startBrowser(result, 'CI')", url)
                            "/default" -> analyzer.evalJS("java.startBrowserAwait(result, 'CI').body()", url).toString()
                            "/dom" -> analyzer.evalJS("java.startBrowserAwait(result, 'CI', false).body()", url).toString()
                            else -> analyzer.startBrowserAwait(url, "CI", true).apply {
                                assertEquals(url, this.url())
                                assertEquals(200, code())
                            }.body
                        }
                    }
                }
            }
            Thread(result).start()
            val activity = monitor.waitForActivityWithTimeout(10000)
            try {
                checkNotNull(activity)
                with(activity.intent) {
                    assertEquals(url, getStringExtra("url"))
                    assertEquals(source.getKey(), getStringExtra("sourceOrigin"))
                    assertEquals(path != "/open", getBooleanExtra("sourceVerificationEnable", false))
                    assertEquals(path != "/dom", getBooleanExtra("refetchAfterSuccess", false))
                }
                expectVisible("CI Document", "CI Web", context.getString(R.string.ok))
                if (path == "/open") {
                    result.get(5, TimeUnit.SECONDS).getOrThrow()
                    capture("browser")
                    lateinit var web: WebView
                    fun awaitHistory(expected: String, back: Boolean) {
                        val until = SystemClock.elapsedRealtime() + 5000
                        while (SystemClock.elapsedRealtime() < until) {
                            var ready = false
                            instrumentation.runOnMainSync {
                                ready = !activity.isFinishing && web.url == expected && web.canGoBack() == back
                            }
                            if (ready) return
                            SystemClock.sleep(50)
                        }
                        error("Unexpected browser history at $expected")
                    }
                    // Tap through the Flutter controls into the actual document.
                    val bounds = android.graphics.Rect()
                    val listening = java.util.concurrent.CountDownLatch(1)
                    instrumentation.runOnMainSync {
                        web = checkNotNull(activity.findViewById<WebView>(R.id.web_view))
                        check(web.getGlobalVisibleRect(bounds))
                        web.evaluateJavascript("document.onclick = () => { location.hash = 'details'; }") {
                            listening.countDown()
                        }
                    }
                    check(listening.await(5, TimeUnit.SECONDS))
                    val now = SystemClock.uptimeMillis()
                    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                        val event = MotionEvent.obtain(now, SystemClock.uptimeMillis(), action,
                            bounds.exactCenterX(), bounds.exactCenterY(), 0)
                        event.source = InputDevice.SOURCE_TOUCHSCREEN
                        try { instrumentation.sendPointerSync(event) } finally { event.recycle() }
                    }
                    awaitHistory("$url#details", true)
                    instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    awaitHistory(url, false)
                } else check(!result.isDone)
                if (path == "/exit") instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                else clickLabel(context.getString(R.string.ok))
                val response = result.get(10, TimeUnit.SECONDS)
                val end = SystemClock.elapsedRealtime() + 5000
                while (!activity.isDestroyed && SystemClock.elapsedRealtime() < end) SystemClock.sleep(50)
                check(activity.isDestroyed)
                when (path) {
                    "/exit" -> assertEquals("验证结果为空", response.exceptionOrNull()?.message)
                    "/dom" -> assertEquals(page.replace("<p>雪</p>", "<p>Changed 😀</p>"), response.getOrThrow())
                    "/default", "/reload" -> assertEquals(page, response.getOrThrow())
                }
                assertEquals(if (path in listOf("/default", "/reload")) 2 else 1, requests.count { it == path })
            } finally {
                instrumentation.removeMonitor(monitor)
                instrumentation.runOnMainSync { if (activity?.isFinishing == false) activity.finish() }
                if (!result.isDone) {
                    SourceVerificationHelp.checkResult(source.getKey())
                    runCatching { result.get(5, TimeUnit.SECONDS) }
                }
                if (result.isDone) SourceVerificationHelp.clearResult(source.getKey())
            }
        }
    } finally {
        server.stop()
    }
}

internal fun verificationFixture(capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val source = BookSource(bookSourceName = "CI image", bookSourceUrl = "https://ci.invalid/image")
    val png = ByteArrayOutputStream()
    val image = Bitmap.createBitmap(120, 50, Bitmap.Config.ARGB_8888)
    image.eraseColor(0xff207868.toInt())
    check(image.compress(Bitmap.CompressFormat.PNG, 100, png))
    image.recycle()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response =
            newFixedLengthResponse(Response.Status.OK, "image/png", png.toByteArray().inputStream(), png.size().toLong())
    }
    server.start()
    val url = "http://127.0.0.1:${server.listeningPort}/test.png"
    try {
        for (submit in listOf(false, true)) {
            if (submit && edit == null) continue
            val result = FutureTask {
                runCatching {
                    runScriptWithContext(EmptyCoroutineContext) {
                        val analyzer = AnalyzeRule(source = source)
                        if (submit) analyzer.evalJS("java.getVerificationCode(result)", url).toString()
                        else analyzer.getVerificationCode(url)
                    }
                }
            }
            val monitor = instrumentation.addMonitor(VerificationCodeActivity::class.java.name, null, false)
            Thread(result).start()
            val activity = monitor.waitForActivityWithTimeout(10000)
            try {
                checkNotNull(activity)
                assertEquals(source.getKey(), activity.intent.getStringExtra("sourceOrigin"))
                assertEquals(url, activity.intent.getStringExtra("imageUrl"))
                expectVisible("CI image", context.getString(R.string.verification_code))
                val end = SystemClock.elapsedRealtime() + 10000
                while (ImageProvider.get(url) == null && SystemClock.elapsedRealtime() < end) SystemClock.sleep(50)
                val bitmap = checkNotNull(ImageProvider.get(url))
                assertEquals(0xff207868.toInt(), bitmap.getPixel(bitmap.width / 2, bitmap.height / 2))
                check(!result.isDone)
                if (submit) {
                    val code = "01雪2"
                    checkNotNull(edit)("", code)
                    clickLabel(context.getString(R.string.ok))
                    assertEquals(code, result.get(10, TimeUnit.SECONDS).getOrThrow())
                } else {
                    capture("verification")
                    instrumentation.runOnMainSync { activity.finish() }
                    assertEquals("验证结果为空", result.get(10, TimeUnit.SECONDS).exceptionOrNull()?.message)
                }
                assertEquals(null, SourceVerificationHelp.getResult(source.getKey()))
            } finally {
                instrumentation.removeMonitor(monitor)
                instrumentation.runOnMainSync { activity?.finish() }
                if (!result.isDone) SourceVerificationHelp.checkResult(source.getKey())
                ImageProvider.remove(url)
            }
        }
    } finally {
        server.stop()
    }
}

internal fun checkVerificationSessions() {
    val origin = "https://ci.invalid/session"
    val domain = "ci-${System.nanoTime()}.invalid"
    try {
        SourceCookies.merge(domain, "first=1", "session=2")
        check(CookieStore.getKey(domain, "session") == "2")
        SourceCookies.remove(domain, "session")
        check(CookieStore.getCookie(domain) == "first=1")
        SourceCookies.merge(domain, "large=" + "x".repeat(5000))
        check(CookieStore.getCookie(domain) == "first=1")
        check(SourceCookies.persistent(domain).contains("large="))
        SourceCookies.remove(domain, "first")
        SourceCookies.remove(domain, "large")
        check(SourceCookies.persistent(domain).isEmpty())
    } finally {
        SourceCookies.remove(domain)
    }
    val queue = com.farfarfun.funread.api.SourceVerification
    var previous = ""
    check(queue.await(origin, EmptyCoroutineContext) { id ->
        previous = id
        queue.answer(id, "first")
        queue.answer(id, "duplicate")
    } == "first")
    check(queue.await(origin, EmptyCoroutineContext) { id ->
        queue.answer(previous, "late")
        queue.answer(null, "unrelated browser")
        queue.answer(id, "second")
    } == "second")
    check(queue.result(origin) == null)
    val job = kotlinx.coroutines.Job()
    check(runCatching { queue.await(origin, job) { job.cancel() } }.exceptionOrNull() is
        java.util.concurrent.CancellationException)
}
