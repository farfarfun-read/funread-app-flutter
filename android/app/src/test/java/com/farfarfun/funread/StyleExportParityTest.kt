package com.farfarfun.funread

import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.model.NativeCore
import com.google.gson.Gson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class StyleExportParityTest {
    @Test
    fun sharedLayoutExportsOnlyTypographySpacingAndHeaderFooterOptions() {
        assumeTrue(NativeCore.available)
        val gson = Gson()
        val selected = Config(name = "雪😀", textFont = "night.otf", bgType = 2, bgStr = "paper.png",
            paragraphIndent = "　", underline = true, pageAnim = 2, tipDividerColor = 42, bgAlpha = 63)
        val layout = Config(name = "共享", textFont = "content://reader/字.ttf", textBold = 2,
            textSize = 29, letterSpacing = -0.27f, lineSpacingExtra = 19, paragraphSpacing = 14,
            titleMode = 2, titleSize = 3, titleTopSpacing = 4, titleBottomSpacing = 5,
            paddingBottom = 11, paddingLeft = 12, paddingRight = 13, paddingTop = 14,
            headerPaddingBottom = 21, headerPaddingLeft = 22, headerPaddingRight = 23, headerPaddingTop = 24,
            footerPaddingBottom = 31, footerPaddingLeft = 32, footerPaddingRight = 33, footerPaddingTop = 34,
            showHeaderLine = true, showFooterLine = false, tipHeaderLeft = 9, tipHeaderMiddle = 8,
            tipHeaderRight = 7, tipFooterLeft = 6, tipFooterMiddle = 5, tipFooterRight = 4,
            tipColor = Int.MIN_VALUE, headerMode = 2, footerMode = 1)
        val input = gson.toJson(selected).toCharArray()
        val output = checkNotNull(NativeCore.exportStyle(input, gson.toJson(layout).toCharArray()))
        val expected = layout.copy(name = selected.name, bgType = 2, bgStr = "paper.png",
            paragraphIndent = "　", underline = true, pageAnim = 2, tipDividerColor = 42, bgAlpha = 63)
        assertEquals(expected, gson.fromJson(output.decodeToString(), Config::class.java))
        assertNull(NativeCore.exportStyle(input, "{}".toCharArray()))
        assertNull(NativeCore.exportStyle(input, charArrayOf('\uD800')))
    }
}
