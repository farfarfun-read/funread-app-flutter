package com.farfarfun.funread

import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.help.config.assetPaths
import com.farfarfun.funread.model.NativeCore
import java.io.File
import com.google.gson.Gson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class StyleExportParityTest {
    @Test
    fun importedFilesUseDevicePathsWithoutMovingBundledImagesOrColors() {
        assumeTrue(NativeCore.available)
        val root = "/device/阅读😀"
        val gson = Gson()
        fun paths(style: Config, hasFont: Boolean) = NativeCore.styleAssets(
            gson.toJson(style).toCharArray(), root.toCharArray(), hasFont
        )?.let { gson.fromJson(it.decodeToString(), Array<String>::class.java).toList() }
        val names = listOf("#123456", "纸😀.jpg", "/old/dir/纸😀.jpg", "/old/", "C:\\paper.jpg")
        for (name in names) for (type in listOf(-1, 0, 1, 2, 3)) {
            val picture = if (type == 2) "$root/bg" + name.substringAfterLast('/').let {
                if (it.isEmpty()) "" else "/$it"
            } else name
            val style = Config(textFont = "雪/繁体.ttf", bgType = type, bgTypeNight = type,
                bgTypeEInk = type, bgStr = name, bgStrNight = name, bgStrEInk = name)
            for (exists in listOf(false, true)) {
                val font = if (exists) "$root/font/雪/繁体.ttf" else ""
                assertEquals(listOf(font, picture, picture, picture), paths(style, exists))
            }
        }
        val unusual = Config(textFont = "书.ttf", letterSpacing = Float.NaN)
        assertEquals("$root/font/书.ttf", unusual.assetPaths(File(root), true).first())
        for (invalid in listOf("dir/..", ".", "bad\u0000name")) {
            val style = Config(bgTypeEInk = 2, bgStrEInk = invalid)
            val error = runCatching { style.assetPaths(File(root), false) }.exceptionOrNull()
            check(error is SecurityException)
        }
        assertNull(paths(Config(textFont = "../file"), true))
        assertNull(paths(Config(bgTypeNight = 2, bgStrNight = "dir/.."), false))
        assertNull(NativeCore.styleAssets(charArrayOf('\uD800'), root.toCharArray(), false))
    }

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
