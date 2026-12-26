package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.github.liuyueyi.quick.transfer.ChineseUtils
import com.github.liuyueyi.quick.transfer.constants.TransType
import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ChineseParityTest {
    @Test
    fun dictionariesMatchTheOriginalForEveryKeyAndReloadAfterRelease() {
        val excluded = File("../../rust/src/api/t2s-exclusions.txt").readLines()
        ChineseUtils.loadExcludeDict(TransType.TRADITIONAL_TO_SIMPLE, excluded)
        for (traditional in listOf(true, false)) {
            val name = if (traditional) "s2t.txt" else "t2s.txt"
            val bytes = File("src/main/assets/chinese/$name").readBytes()
            val original = checkNotNull(ChineseUtils::class.java.getResourceAsStream("/tc/$name"))
            assertArrayEquals(original.use { it.readBytes() }, bytes)
            NativeCore.clearChinese()
            assertNull(NativeCore.chinese(charArrayOf('字'), traditional) { byteArrayOf() })
            var loads = 0
            fun compare(text: String) {
                val expected = if (traditional) ChineseUtils.s2t(text) else ChineseUtils.t2s(text)
                val converted = NativeCore.chinese(text.toCharArray(), traditional) {
                    loads++
                    bytes
                }
                assertEquals(name, expected, checkNotNull(converted).concatToString())
            }
            compare("")
            compare("😀\ud800\n" + excluded.joinToString("\u0000") + "\udfff")
            bytes.decodeToString().lineSequence().filter { '=' in it && !it.startsWith('#') }
                .map { it.substringBefore('=') }.chunked(512).forEach { keys ->
                    compare(keys.joinToString("\u0000"))
                    compare(keys.joinToString(""))
                }
            assertEquals(1, loads)
            NativeCore.clearChinese()
            compare("髮型 发型 𠗣 㓆")
            assertEquals(2, loads)
        }
    }
}
