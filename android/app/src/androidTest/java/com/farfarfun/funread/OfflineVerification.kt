package com.farfarfun.funread

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.source.SourceVerificationHelp
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.ui.association.VerificationCodeActivity
import com.script.rhino.runScriptWithContext
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.ByteArrayOutputStream
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeUnit
import kotlin.coroutines.EmptyCoroutineContext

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
