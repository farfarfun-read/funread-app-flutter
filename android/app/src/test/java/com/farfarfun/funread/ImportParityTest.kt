package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.importBookDraft
import com.farfarfun.funread.api.EditorInput
import com.farfarfun.funread.api.EditorKind
import com.farfarfun.funread.api.editorInput
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.ui.book.import.finishImport
import com.farfarfun.funread.api.importGroup
import com.farfarfun.funread.api.importKind
import com.farfarfun.funread.api.importRoute
import com.farfarfun.funread.ui.association.historyAction
import com.farfarfun.funread.ui.association.legacyImportKind
import com.farfarfun.funread.ui.association.legacyImportRoute
import org.junit.Assert.assertEquals
import org.junit.Test

class ImportParityTest {
    @Test
    fun ruleIdsReserveLaterEntriesBeforeFillingGaps() {
        val input = """[{name:"雪😀"},{id:"7"},{id:null},{id:8}]"""
        assertEquals("""[{"name":"雪😀","id":9},{"id":"7"},{"id":10},{"id":8}]""",
            NativeCore.numberedRules(input.toCharArray(), 7)?.concatToString())
        assertEquals(null, NativeCore.numberedRules("[1]".toCharArray(), 7))
    }

    @Test
    fun fileNamesRejectPathTraversalAndPreserveUnicode() {
        for (name in listOf("　", ".", "..", "dir/", "/root", "../x", "a\\b", "x\u0000y", "雪😀", "abc", ".text")) {
            val expected = name.isNotBlank() && name != "." && name != ".." && name == java.io.File(name).name &&
                '\\' !in name && '\u0000' !in name
            assertEquals(expected, NativeCore.importName(name.toCharArray()))
        }
    }

    @Test
    fun editorInputsKeepSourceSpecificRoutesAndStopRepeatedLinks() = kotlinx.coroutines.runBlocking {
        for (input in listOf("", "  ", "https://a", "HTTPſ://a", " [] ", "{}", "　{ruleFindUrl}",
            "[{ruleSearchUrl}]", "[", "file:///a", " {雪😀} ", " https://a")) {
            val book = input.startsWith("https://", true)
            val array = input.trim().startsWith("[") && input.trim().endsWith("]")
            val obj = input.trim().startsWith("{") && input.trim().endsWith("}")
            val old = input.contains("ruleFindUrl") || input.contains("ruleSearchUrl")
            assertEquals(when {
                book -> EditorInput.Url
                array -> if (old) EditorInput.OldArray else EditorInput.Array
                obj -> if (old) EditorInput.OldObject else EditorInput.Object
                else -> EditorInput.Invalid
            }, editorInput(EditorKind.Book, input))
            assertEquals(if (obj) EditorInput.Object else EditorInput.Invalid, editorInput(EditorKind.Rss, input))
            assertEquals(when {
                obj -> EditorInput.Object
                array -> EditorInput.Array
                else -> EditorInput.Invalid
            }, editorInput(EditorKind.Tts, input))
        }
        val visited = mutableListOf<String>()
        val cycle = runCatching {
            importBookDraft("https://a") { visited.add(it); if (it.endsWith("a")) "https://b" else "https://a" }
        }
        assertEquals(listOf("https://a", "https://b"), visited)
        assertEquals("书源导入地址循环", cycle.exceptionOrNull()?.message)
    }

    @Test
    fun delayedImportOnlyClearsTheSubmittedRowsEvenWhenTheirHashChanges() {
        val first = RemoteBook("a.txt", "/a", 1, 2, "txt")
        val second = first.copy(filename = "b.txt", path = "/b")
        val later = first.copy(filename = "c.txt", path = "/c")
        val selected = hashSetOf(first, second)
        val submitted = selected.toHashSet()
        selected.remove(second)
        val reloaded = second.copy()
        selected.add(reloaded)
        selected.add(later)
        first.isOnBookShelf = true
        selected.finishImport(submitted)
        assertEquals(setOf(reloaded, later), selected)
        selected.finishImport(selected.toHashSet())
        assertEquals(emptySet<RemoteBook>(), selected)
    }

    @Test
    fun appendedGroupIsOneUnsplitValueAfterTrimmedUniqueExistingGroups() {
        val parts = listOf("", "a", "a ", " 中文", "\u001C雪\u0085", "😀", "a;b", "\u00a0", "\u3000")
        for (first in parts) for (second in parts) for (separator in listOf(",", ";", "，", "；")) {
            val current = "$first$separator$second$separator$first"
            for (group in listOf("a", "a;b", "雪", "😀")) {
                val names = linkedSetOf<String>()
                current.split(Regex("[,;，；]")).map { it.trim() }.filterTo(names) { it.isNotBlank() }
                names.add(group)
                val expected = names.joinToString(",")
                assertEquals(expected, NativeCore.appendImportGroup(current.toCharArray(), group.toCharArray())?.concatToString())
                assertEquals(expected, importGroup(current, group, true))
                assertEquals(group, importGroup(current, group, false))
            }
        }
        assertEquals("a", importGroup(null, "a", true))
        assertEquals("\uD800,a", importGroup("\uD800", "a", true))
    }

    @Test
    fun onlineImportHistoryKeepsDistinctLinksAndDeletesEvenWhenCancelled() {
        for (input in listOf("", "{}", "http://a", "HTTPS://雪", "httpſ://a", " https://a", "content://a")) {
            val link = input.startsWith("http://", true) || input.startsWith("https://", true)
            assertEquals(if (link) 1 else 0, historyAction(input, known = false, remove = false))
            assertEquals(0, historyAction(input, known = true, remove = false))
            assertEquals(-1, historyAction(input, known = true, remove = true))
            assertEquals(0, historyAction(input, known = false, remove = true))
        }
    }

    @Test
    fun modernPathsAndLegacyHostsAreCaseSensitive() {
        val hosts = listOf("", "import", "booksource", "rsssource", "replace", "bookSource", "未知")
        val paths = listOf("", "/bookSource", "/rssSource", "/replaceRule", "/textTocRule", "/httpTTS",
            "/dictRule", "/theme", "/readConfig", "/addToBookshelf", "/importonline", "/booksource",
            "/bookSource/", "/importOnline", "/\u0000")
        for (host in hosts) for (path in paths) {
            assertEquals("$host$path", legacyImportRoute(path, host), importRoute(path, host))
        }
    }

    @Test
    fun firstMatchingFieldWinsIndependentOfFileOrder() {
        val fields = listOf("bookSourceUrl", "sourceUrl", "pattern", "themeName", "showRule", "name", "rule", "url")
        for (mask in 0 until (1 shl fields.size)) {
            val keys = fields.filterIndexed { i, _ -> mask and (1 shl i) != 0 } + "SourceUrl"
            val expected = legacyImportKind(keys.toSet())
            assertEquals(keys.toString(), expected, importKind(keys.toSet()))
            assertEquals(keys.toString(), expected, NativeCore.importKind(keys.reversed().toTypedArray()))
        }
    }
}
