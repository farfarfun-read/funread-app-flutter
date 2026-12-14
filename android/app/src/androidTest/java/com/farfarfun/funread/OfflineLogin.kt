package com.farfarfun.funread

import android.content.Intent
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.GSON
import org.junit.Assert.assertEquals

internal fun sourceLoginFixture(capture: (String) -> Unit) {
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
    fun awaitVariable(value: String) {
        val until = SystemClock.elapsedRealtime() + 10000
        while (source.getVariable() != value && SystemClock.elapsedRealtime() < until) SystemClock.sleep(50)
        assertEquals(value, source.getVariable())
    }
    dao.insert(source)
    try {
        check(source.putLoginInfo(GSON.toJson(before)))
        ActivityScenario.launch<SourceLoginActivity>(intent).use {
            expectVisible("CI First", "Preview", absent = "demo")
            capture("sourceLogin")
            changeField("CI First", "CI Second")
            clickLabel("Preview")
            awaitVariable("CI Second")
            assertEquals(before, source.getLoginInfoMap())
            clickLabel(context.getString(R.string.ok), ignoreCase = true)
            awaitVariable("submitted")
            assertEquals(after, source.getLoginInfoMap())
        }
        ActivityScenario.launch<SourceLoginActivity>(intent).use {
            expectVisible("CI Second", "Preview", absent = "demo")
            changeField("CI Second", "discarded")
        }
        assertEquals(after, source.getLoginInfoMap())
    } finally {
        source.removeLoginInfo()
        source.setVariable(null)
        dao.delete(source)
    }
}
