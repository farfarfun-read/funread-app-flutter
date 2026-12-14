package com.farfarfun.funread.constant

import java.util.regex.Pattern
import com.farfarfun.funread.model.NativeCore

@Suppress("RegExpRedundantEscape", "unused")
object AppPattern {
    val JS_PATTERN: Pattern =
        Pattern.compile("<js>([\\w\\W]*?)</js>|@js:([\\w\\W]*)", Pattern.CASE_INSENSITIVE)
    val EXP_PATTERN: Pattern = Pattern.compile("\\{\\{([\\w\\W]*?)\\}\\}")

    //匹配格式化后的图片格式
    val imgPattern: Pattern = Pattern.compile("<img[^>]*src=['\"]([^'\"]*(?:['\"][^>]+\\})?)['\"][^>]*>")

    internal data class ImageTag(val start: Int, val end: Int, val src: String)

    internal fun images(text: String): Sequence<ImageTag> {
        if ("<img" !in text) return emptySequence()
        return sequence {
            val ranges = if (NativeCore.available) NativeCore.imageRanges(text.toCharArray()) else null
            if (ranges == null) {
                val matcher = imgPattern.matcher(text)
                while (matcher.find()) yield(ImageTag(matcher.start(), matcher.end(), matcher.group(1)!!))
            } else {
                for (i in ranges.indices step 4) {
                    yield(ImageTag(ranges[i], ranges[i + 1], text.substring(ranges[i + 2], ranges[i + 3])))
                }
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

    val nameRegex = Regex("\\s+作\\s*者.*|\\s+\\S+\\s+著")
    val authorRegex = Regex("^\\s*作\\s*者[:：\\s]+|\\s+著")
    internal val unicodeSpaces = Regex("\\s").matches("　")

    internal fun stripCredit(text: String, author: Boolean): String {
        if ('著' !in text && '作' !in text) return text
        if (NativeCore.available && '\u000b' !in text && '\u000c' !in text) {
            NativeCore.stripCredit(text.toCharArray(), author, unicodeSpaces)?.let { return it.concatToString() }
        }
        return text.replace(if (author) authorRegex else nameRegex, "")
    }
    val fileNameRegex = Regex("[\\\\/:*?\"<>|.]")
    val fileNameRegex2 = Regex("[\\\\/:*?\"<>|]")
    val splitGroupRegex = Regex("[,;，；]")
    val titleNumPattern: Pattern = Pattern.compile("(第)(.+?)(章)")

    //书源调试信息中的各种符号
    val debugMessageSymbolRegex = Regex("[⇒◇┌└≡]")

    //本地书籍支持类型
    val bookFileRegex = Regex(".*\\.(txt|epub|umd|pdf|mobi|azw3|azw)", RegexOption.IGNORE_CASE)
    //压缩文件支持类型
    val archiveFileRegex = Regex(".*\\.(zip|rar|7z)$", RegexOption.IGNORE_CASE)

    enum class FileKind { UNKNOWN, BOOK, ARCHIVE }

    fun fileKind(name: String): FileKind {
        if (NativeCore.available) {
            FileKind.entries.getOrNull(NativeCore.importFileKind(name.toCharArray()))?.let { return it }
        }
        return when {
            bookFileRegex.matches(name) -> FileKind.BOOK
            archiveFileRegex.matches(name) -> FileKind.ARCHIVE
            else -> FileKind.UNKNOWN
        }
    }

    /**
     * 所有标点
     */
    val bdRegex = Regex("(\\p{P})+")

    /**
     * 换行
     */
    val rnRegex = Regex("[\\r\\n]")

    /**
     * 不发音段落判断
     */
    val notReadAloudRegex = Regex("^(\\s|\\p{C}|\\p{P}|\\p{Z}|\\p{S})+$")

    internal fun silentParagraph(text: String): Boolean {
        if (!NativeCore.available) return text.matches(notReadAloudRegex)
        // Use the device's Unicode version. A trailing low surrogate has type Cs, also silent.
        val types = ByteArray(text.length) { Character.getType(text.codePointAt(it)).toByte() }
        return NativeCore.silentParagraph(types)
    }

    internal fun speechText(text: String) = if (silentParagraph(text)) "" else text

    val xmlContentTypeRegex = "(application|text)/\\w*\\+?xml.*".toRegex()

    val semicolonRegex = ";".toRegex()

    val equalsRegex = "=".toRegex()

    val spaceRegex = "\\s+".toRegex()

    val regexCharRegex = "[{}()\\[\\].+*?^$\\\\|]".toRegex()

    val LFRegex = "\n".toRegex()
}
