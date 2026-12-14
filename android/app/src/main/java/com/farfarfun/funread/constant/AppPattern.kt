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

    val xmlContentTypeRegex = "(application|text)/\\w*\\+?xml.*".toRegex()

    val semicolonRegex = ";".toRegex()

    val equalsRegex = "=".toRegex()

    val spaceRegex = "\\s+".toRegex()

    val regexCharRegex = "[{}()\\[\\].+*?^$\\\\|]".toRegex()

    val LFRegex = "\n".toRegex()
}
