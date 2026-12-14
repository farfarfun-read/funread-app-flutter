package com.farfarfun.funread

import com.farfarfun.funread.help.source.sourceScriptEnd
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class SourceScriptParityTest {
    @Test
    fun sourceHeadersAndDiscoveryIgnoreCaseButRssAndLoginDoNot() {
        assumeTrue(NativeCore.available)
        for (ignore in listOf(false, true)) {
            for (prefix in listOf("@", "<", " <", "")) for (name in listOf("js", "Js", "jS", "JS", "jſ", "j", "")) {
                for (sep in listOf(":", ">", ">>", "")) for (body in listOf("", "雪😀", "a<b", "\uD800", "😀</js>", "</js>tail<x>")) {
                    val text = prefix + name + sep + body
                    val expected = when {
                        text.startsWith("@js:", ignore) -> text.length
                        text.startsWith("<js>", ignore) -> text.lastIndexOf("<")
                        else -> -1
                    }
                    assertEquals(text, expected, NativeCore.sourceScriptEnd(text.toCharArray(), ignore))
                    assertEquals(text, expected, text.sourceScriptEnd(ignore))
                }
            }
        }
    }
}
