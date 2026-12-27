package com.farfarfun.funread

import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.help.config.installAssets
import com.farfarfun.funread.model.NativeCore
import org.junit.rules.TemporaryFolder
import com.google.gson.Gson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class StyleExportParityTest {
    @get:org.junit.Rule
    val temp = TemporaryFolder()

    @Test
    fun themeNamesMergeInPlaceAndKeepTheLastImportedValue() {
        val names = arrayOf("雪", "雪", "abc", "a\u0000b", "😀", "abc", "abc", "\uD800", "😀", "雪", "\uD801")
        for (saved in 0..names.size) {
            val expected = (0 until saved).toMutableList()
            for (index in saved until names.size) {
                val slot = expected.indexOfFirst { names[it] == names[index] }
                if (slot < 0) expected.add(index) else expected[slot] = index
            }
            assertEquals(expected, NativeCore.themeOrder(saved, names)?.toList())
        }
        assertNull(NativeCore.themeOrder(names.size + 1, names))
    }

    @Test
    fun importedFilesUseDevicePathsWithoutMovingBundledImagesOrColors() {
        val root = temp.newFolder("阅读😀")
        val source = temp.newFolder("archive")
        val fontFile = source.resolve("雪/繁体.ttf")
        check(fontFile.parentFile!!.mkdir())
        fun paths(style: Config, hasFont: Boolean): List<String> {
            if (hasFont) fontFile.writeText("fixture") else fontFile.delete()
            return style.installAssets(root, source)
        }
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
        source.resolve("书.ttf").writeText("fixture")
        assertEquals("$root/font/书.ttf", unusual.installAssets(root, source).first())
        for (invalid in listOf("dir/..", ".", "bad\u0000name")) {
            val style = Config(bgTypeEInk = 2, bgStrEInk = invalid)
            val error = runCatching { style.installAssets(root, source) }.exceptionOrNull()
            check(error is SecurityException)
        }
        check(runCatching { paths(Config(textFont = "../file"), true) }.exceptionOrNull() is SecurityException)
        check(runCatching { paths(Config(bgTypeNight = 2, bgStrNight = "dir/.."), false) }.exceptionOrNull() is SecurityException)
        assertNull(NativeCore.styleAssets(charArrayOf('\uD800'), root.path, source.path))
    }

    @Test
    fun sharedLayoutExportsOnlyTypographySpacingAndHeaderFooterOptions() {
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
