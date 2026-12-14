package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.association.legacyImportKind
import com.farfarfun.funread.ui.association.legacyImportRoute
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class ImportParityTest {
    @Test
    fun modernPathsAndLegacyHostsAreCaseSensitive() {
        assumeTrue(NativeCore.available)
        val hosts = listOf("", "import", "booksource", "rsssource", "replace", "bookSource", "未知")
        val paths = listOf("", "/bookSource", "/rssSource", "/replaceRule", "/textTocRule", "/httpTTS",
            "/dictRule", "/theme", "/readConfig", "/addToBookshelf", "/importonline", "/booksource",
            "/bookSource/", "/importOnline", "/\u0000")
        for (host in hosts) for (path in paths) {
            assertEquals("$host$path", legacyImportRoute(path, host), NativeCore.importRoute(path, host))
        }
    }

    @Test
    fun firstMatchingFieldWinsIndependentOfFileOrder() {
        assumeTrue(NativeCore.available)
        val fields = listOf("bookSourceUrl", "sourceUrl", "pattern", "themeName", "showRule", "name", "rule", "url")
        for (mask in 0 until (1 shl fields.size)) {
            val keys = fields.filterIndexed { i, _ -> mask and (1 shl i) != 0 } + "SourceUrl"
            val expected = legacyImportKind(keys.toSet())
            assertEquals(keys.toString(), expected, NativeCore.importKind(keys.toTypedArray()))
            assertEquals(keys.toString(), expected, NativeCore.importKind(keys.reversed().toTypedArray()))
        }
    }
}
