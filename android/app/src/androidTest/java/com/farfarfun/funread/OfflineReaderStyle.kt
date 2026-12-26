package com.farfarfun.funread

import android.net.Uri
import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.ui.book.read.config.BgTextConfigDialog
import com.farfarfun.funread.utils.GSON
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import com.farfarfun.funread.utils.externalFiles
import org.junit.Assert.assertEquals
import java.io.File
import java.util.zip.ZipFile

internal fun readerStyleArchive(dialog: BgTextConfigDialog) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val dir = File(context.cacheDir, "CI Style ZIP")
    val font = File(dir, "CI 数字.ttf")
    val paper = File(dir, "CI 背景.jpg")
    val localFont = File(context.externalFiles, "font/${font.name}")
    val localPaper = File(context.externalFiles, "bg/${paper.name}")
    val missing = File(context.externalFiles, "bg/CI absent.jpg")
    val old = ReadBookConfig.durConfig
    val shared = ReadBookConfig.shareConfig
    val share = ReadBookConfig.shareLayout
    val style = Config(name = "雪😀", textSize = 17, paragraphIndent = "　", underline = true,
        bgType = 2, bgStr = paper.path, bgTypeNight = 2, bgStrNight = paper.path,
        bgTypeEInk = 2, bgStrEInk = "/old/device/${missing.name}")
    val layout = Config(name = "CI 排版", textSize = 27, textFont = font.path, paddingLeft = 38)
    val archive = File(dir, "${layout.name}.zip")
    check(!localFont.exists() && !localPaper.exists() && !missing.exists() && dir.mkdir())
    try {
        fun asset(name: String) = context.assets.open(name).use { it.readBytes() }
        font.writeBytes(asset("font/number.ttf"))
        paper.writeBytes(asset("bg/" + checkNotNull(context.assets.list("bg")).first()))
        instrumentation.runOnMainSync {
            ReadBookConfig.durConfig = style
            ReadBookConfig.shareLayout = true
            ReadBookConfig.shareConfig = layout
            // Both APKs receive the folder picker result, even though the dialog superclass changed.
            val type = dialog.javaClass
            val export = runCatching { type.getDeclaredMethod("exportConfig", Uri::class.java) }
                .getOrElse { type.superclass!!.getDeclaredMethod("exportConfig", Uri::class.java) }
            export.isAccessible = true
            export.invoke(dialog, Uri.fromFile(dir))
        }
        val deadline = SystemClock.elapsedRealtime() + 10000
        while (runCatching { ZipFile(archive).use { it.size() } }.isFailure) {
            check(SystemClock.elapsedRealtime() < deadline) { "No readable style archive in ${dir.list()?.toList()}" }
            SystemClock.sleep(50)
        }
        val expected = style.copy(textSize = 27, textFont = font.name, paddingLeft = 38)
        ZipFile(archive).use { zip ->
            assertEquals(listOf(font.name, "readConfig.json", paper.name),
                zip.entries().asSequence().map { it.name }.toList())
            val json = zip.getInputStream(zip.getEntry("readConfig.json")).bufferedReader().use { it.readText() }
            assertEquals(expected, GSON.fromJson(json, Config::class.java))
        }
        val imported = expected.copy(textFont = localFont.path, bgStr = localPaper.path,
            bgStrNight = localPaper.path, bgStrEInk = missing.path)
        assertEquals(imported, ReadBookConfig.import(archive.readBytes()))
        check(!missing.exists() && localFont.readBytes().contentEquals(font.readBytes()))
        check(localPaper.readBytes().contentEquals(paper.readBytes()))
        localFont.writeText("existing font")
        localPaper.writeText("existing image")
        assertEquals(imported, ReadBookConfig.import(archive.readBytes()))
        assertEquals("existing font", localFont.readText())
        assertEquals("existing image", localPaper.readText())
        fun import(config: Config): Config {
            val bytes = ByteArrayOutputStream()
            ZipOutputStream(bytes).use {
                it.putNextEntry(ZipEntry("readConfig.json"))
                it.write(GSON.toJson(config).toByteArray())
                it.closeEntry()
            }
            return ReadBookConfig.import(bytes.toByteArray())
        }
        assertEquals(imported.copy(textFont = ""), import(expected))
        val bad = expected.copy(bgTypeNight = 0, bgStrNight = "invalid")
        check(runCatching { import(bad) }.exceptionOrNull() is IllegalArgumentException)
    } finally {
        instrumentation.runOnMainSync {
            ReadBookConfig.shareLayout = share
            ReadBookConfig.durConfig = old
            ReadBookConfig.shareConfig = shared
        }
        localFont.delete()
        localPaper.delete()
        dir.deleteRecursively()
    }
}
