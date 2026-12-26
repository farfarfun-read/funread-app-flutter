package com.farfarfun.funread.model.analyzeRule

import androidx.annotation.Keep
import com.farfarfun.funread.model.NativeCore

// Book source scripts inspect the maps and call these methods directly.
@Keep
class QueryTTF(buffer: ByteArray) {
    @JvmField val unicodeToGlyph = HashMap<Int, String?>()
    @JvmField val glyphToUnicode = HashMap<String?, Int>()
    @JvmField val unicodeToGlyphId = HashMap<Int, Int>()
    private val glyphs: Array<*>

    init {
        val tables = NativeCore.fontTables(buffer) ?: throw java.nio.BufferUnderflowException()
        val pairs = tables[0] as IntArray
        glyphs = tables[1] as Array<*>
        for (i in pairs.indices step 2) unicodeToGlyphId[pairs[i]] = pairs[i + 1]
        for ((code, id) in unicodeToGlyphId) {
            if (id !in glyphs.indices) continue
            val glyph = getGlyfById(id)
            unicodeToGlyph[code] = glyph
            if (glyph != null) glyphToUnicode[glyph] = code
        }
    }

    fun getGlyfById(id: Int) = glyphs[id] as String?
    fun getGlyfIdByUnicode(code: Int) = unicodeToGlyphId[code] ?: 0
    fun getGlyfByUnicode(code: Int) = unicodeToGlyph[code]
    fun getUnicodeByGlyf(glyph: String?) = glyphToUnicode[glyph] ?: 0
    fun isBlankUnicode(code: Int) = when (code) {
        9, 32, 160, 0x2002, 0x2003, 0x2007, in 0x200a..0x200d, 0x202f, 0x205f -> true
        else -> false
    }
}
