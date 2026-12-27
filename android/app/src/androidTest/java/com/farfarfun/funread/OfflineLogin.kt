package com.farfarfun.funread

import android.content.Intent
import android.os.SystemClock
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import com.farfarfun.funread.help.http.CookieStore
import fi.iki.elonen.NanoHTTPD
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.ui.login.SourceLoginViewModel
import com.farfarfun.funread.utils.GSON
import org.junit.Assert.assertEquals

internal fun sourceLoginFixture(original: Boolean = false, capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val source = BookSource(
        bookSourceUrl = "https://login-fixture.invalid", bookSourceName = "CI Login",
        loginUrl = "@js:function login() { source.setVariable('submitted'); }",
        loginUi = """[{"type":"text","name":"User"},{"type":"password","name":"Pass"},
            {"name":"Preview","type":"button","action":"source.setVariable(String(result.get('User')))"}]"""
    )
    val dao = appDb.bookSourceDao
    val before = mapOf("User" to "CI First", "Pass" to "demo")
    val after = before + ("User" to "CI Second")
    val key = source.getKey()
    check(dao.getBookSource(key) == null && source.getLoginInfo() == null && source.getVariable().isEmpty())
    val intent = Intent(context, SourceLoginActivity::class.java)
        .putExtra("type", "bookSource").putExtra("key", key)
    fun expectForm(user: String) {
        expectVisible(user, "Preview", "Pass")
        // API 35 exposes native EditText's synthetic password in the original APK.
        val tree = checkNotNull(InstrumentationRegistry.getInstrumentation().uiAutomation.rootInActiveWindow)
        assertEquals("password exposed to accessibility", original, before.getValue("Pass") in visibleText(tree))
    }
    fun awaitVariable(value: String) {
        val until = SystemClock.elapsedRealtime() + 10000
        while (source.getVariable() != value && SystemClock.elapsedRealtime() < until) SystemClock.sleep(50)
        assertEquals(value, source.getVariable())
    }
    dao.insert(source)
    try {
        check(source.putLoginInfo(GSON.toJson(before)))
        ActivityScenario.launch<SourceLoginActivity>(intent).use {
            expectForm("CI First")
            capture("sourceLogin")
            changeFieldAndWait("CI First", "CI Second")
            expectVisible("CI Second", absent = "CI First")
            clickLabel("Preview")
            awaitVariable("CI Second")
            assertEquals(before, source.getLoginInfoMap())
            clickLabel(context.getString(R.string.ok), ignoreCase = true)
            awaitVariable("submitted")
            assertEquals(after, source.getLoginInfoMap())
        }
        ActivityScenario.launch<SourceLoginActivity>(intent).use {
            expectForm("CI Second")
            changeFieldAndWait("CI Second", "discarded")
            expectVisible("discarded", absent = "CI Second")
        }
        assertEquals(after, source.getLoginInfoMap())
    } finally {
        source.removeLoginInfo()
        source.setVariable(null)
        dao.delete(source)
    }
}

internal fun webLoginFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val requests = LinkedBlockingQueue<Map<String, String>>()
    val path = "/fixture-login/"
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            if (session.uri != path) return newFixedLengthResponse("")
            // NanoHTTPD reuses a session's header map on keep-alive connections.
            requests.add(session.headers.toMap())
            val html = """<meta name="viewport" content="width=device-width"><h2>CI Login Document</h2>"""
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", html).apply {
                addHeader("Cache-Control", "no-store")
                addHeader("Set-Cookie", "ci_signin=ok; Path=$path; SameSite=Lax")
            }
        }
    }
    val key = "https://web-login-fixture.invalid"
    val dao = appDb.bookSourceDao
    check(dao.getBookSource(key) == null && CookieStore.getCookie(key).isEmpty())
    server.start()
    val url = "http://127.0.0.1:${server.listeningPort}$path"
    val source = BookSource(bookSourceUrl = key, bookSourceName = "CI Page",
        loginUrl = url, header = """{"User-Agent":"CI-WebView","X-Reader":"offline"}""")
    try {
        dao.insert(source)
        val intent = Intent(context, SourceLoginActivity::class.java)
            .putExtra("type", "bookSource").putExtra("key", key)
        ActivityScenario.launch<SourceLoginActivity>(intent).use { scenario ->
            fun request(stage: String): Map<String, String> {
                val headers = checkNotNull(requests.poll(10, TimeUnit.SECONDS)) { "Missing $stage" }
                assertEquals(stage, "CI-WebView", headers["user-agent"])
                assertEquals("$stage header names: ${headers.keys}", "offline", headers["x-reader"])
                return headers
            }
            val ok = context.getString(R.string.ok)
            expectVisible("CI Page", ok)
            scenario.onActivity {
                val headers = ViewModelProvider(it)[SourceLoginViewModel::class.java].headerMap
                assertEquals("login config", "CI-WebView", headers["User-Agent"])
                assertEquals("login config", "offline", headers["X-Reader"])
            }
            request("initial")
            val ready = SystemClock.elapsedRealtime() + 10000
            while (CookieStore.getKey(key, "ci_signin") != "ok" && SystemClock.elapsedRealtime() < ready) {
                SystemClock.sleep(50)
            }
            assertEquals("ok", CookieStore.getKey(key, "ci_signin"))
            capture("webLogin")
            clickLabel(ok, ignoreCase = true)
            check(request("confirm")["cookie"].orEmpty().contains("ci_signin=ok"))
            val end = SystemClock.elapsedRealtime() + 10000
            while (scenario.state != Lifecycle.State.DESTROYED && SystemClock.elapsedRealtime() < end) {
                SystemClock.sleep(50)
            }
            assertEquals(Lifecycle.State.DESTROYED, scenario.state)
            check(requests.isEmpty())
        }
    } finally {
        server.stop()
        android.webkit.CookieManager.getInstance().setCookie(url, "ci_signin=; Path=$path; Max-Age=0")
        CookieStore.removeCookie(key)
        dao.delete(source)
    }
}
