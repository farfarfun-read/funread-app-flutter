package com.farfarfun.funread

import com.farfarfun.funread.ui.widget.dialog.plainTextPreview
import org.junit.Assert.assertEquals
import org.junit.Test

class TextDialogTest {
    @Test
    fun plainTextCutoffIncludesExactLimitAndDoesNotRoundSurrogates() {
        val prefix = "a".repeat(32767)
        val notice = "\n\n数据太大，无法全部显示…"
        assertEquals(prefix, plainTextPreview(prefix))
        assertEquals(prefix + "雪" + notice, plainTextPreview(prefix + "雪"))
        assertEquals(prefix + "\ud83d" + notice, plainTextPreview(prefix + "😀rest"))
    }
}
