package com.farfarfun.funread.constant

import com.farfarfun.funread.api.imageRanges
import java.util.regex.Pattern
import com.farfarfun.funread.model.NativeCore

@Suppress("RegExpRedundantEscape", "unused")
object AppPattern {
    val JS_PATTERN: Pattern =
        Pattern.compile("<js>([\\w\\W]*?)</js>|@js:([\\w\\W]*)", Pattern.CASE_INSENSITIVE)
    val EXP_PATTERN: Pattern = Pattern.compile("\\{\\{([\\w\\W]*?)\\}\\}")

    //匹配格式化后的图片格式
    internal data class ImageTag(val start: Int, val end: Int, val src: String)

    internal fun images(text: String): Sequence<ImageTag> {
        if ("<img" !in text) return emptySequence()
        return sequence {
            val ranges = imageRanges(text)
            for (i in ranges.indices step 4) {
                yield(ImageTag(ranges[i], ranges[i + 1], text.substring(ranges[i + 2], ranges[i + 3])))
            }
        }
    }

    internal fun inlineImages(content: String, sources: MutableList<String>, marker: String): String {
        val text = content.replace(marker, "▣")
        if ("<img" !in text) return text
        return buildString {
            var offset = 0
            for (image in images(text)) {
                append(text, offset, image.start)
                append(marker)
                sources.add(image.src)
                offset = image.end
            }
            append(text, offset, text.length)
        }
    }

    //dataURL图片类型
    val dataUriRegex = Regex("^data:.*?;base64,(.*)")

    // Android ICU and the host JVM disagree on line endings and case folding.
    internal val extraBreaks = !Regex(".").matches("\u000b")
    private val foldI = Regex("i", RegexOption.IGNORE_CASE).matches("İ")
    internal val unicodeSpaces = Regex("\\s").matches("　")

    internal fun stripCredit(text: String, author: Boolean): String {
        if ('著' !in text && '作' !in text) return text
        return checkNotNull(NativeCore.stripCredit(text.toCharArray(), author, unicodeSpaces, extraBreaks)).concatToString()
    }
    val splitGroupRegex = Regex("[,;，；]")
    val titleNumPattern: Pattern = Pattern.compile("(第)(.+?)(章)")

    //书源调试信息中的各种符号
    val debugMessageSymbolRegex = Regex("[⇒◇┌└≡]")

    enum class FileKind { UNKNOWN, BOOK, ARCHIVE }

    fun fileKind(name: String) =
        FileKind.entries[NativeCore.importFileKind(name.toCharArray(), extraBreaks, foldI)]

    /**
     * 所有标点
     */
    val bdRegex = Regex("(\\p{P})+")

    /**
     * 换行
     */
    val rnRegex = Regex("[\\r\\n]")

    val xmlContentTypeRegex = "(application|text)/\\w*\\+?xml.*".toRegex()

    val semicolonRegex = ";".toRegex()

    val equalsRegex = "=".toRegex()

    val spaceRegex = "\\s+".toRegex()

    val regexCharRegex = "[{}()\\[\\].+*?^$\\\\|]".toRegex()

    val LFRegex = "\n".toRegex()
}
