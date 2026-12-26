package com.farfarfun.funread

// The original ordered replacements, with ICU character classes selectable on the JVM.
internal class OriginalHtmlFormatter(unicode: Boolean = false) {
    private val flags = if (unicode) "(?U)" else ""
    private val nbspRegex = "(&nbsp;)+".toRegex()
    private val espRegex = "(&ensp;|&emsp;)".toRegex()
    private val noPrintRegex = "(&thinsp;|&zwnj;|&zwj;|\u2009|\u200C|\u200D)".toRegex()
    private val wrapHtmlRegex = "${flags}</?(?:div|p|br|hr|h\\d|article|dd|dl)[^>]*>".toRegex()
    private val commentRegex = "<!--[^>]*-->".toRegex() //注释
    private val notImgHtmlRegex = "</?(?!img)[a-zA-Z]+(?=[ >])[^<>]*>".toRegex()
    private val otherHtmlRegex = "</?[a-zA-Z]+(?=[ >])[^<>]*>".toRegex()
    private val indent1Regex = "${flags}\\s*\\n+\\s*".toRegex()
    private val indent2Regex = "${flags}^[\\n\\s]+".toRegex()
    private val lastRegex = "${flags}[\\n\\s]+$".toRegex()

    fun format(html: String, keepImages: Boolean): String {
        return html.replace(nbspRegex, " ")
            .replace(espRegex, " ")
            .replace(noPrintRegex, "")
            .replace(wrapHtmlRegex, "\n")
            .replace(commentRegex, "")
            .replace(if (keepImages) notImgHtmlRegex else otherHtmlRegex, "")
            .replace(indent1Regex, "\n　　")
            .replace(indent2Regex, "　　")
            .replace(lastRegex, "")
    }
}
