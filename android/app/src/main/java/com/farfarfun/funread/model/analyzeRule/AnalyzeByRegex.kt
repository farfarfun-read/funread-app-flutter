package com.farfarfun.funread.model.analyzeRule

import androidx.annotation.Keep
import androidx.collection.LruCache
import java.util.regex.Pattern

@Keep
object AnalyzeByRegex {

    private val patternCache = LruCache<String, Pattern>(128)

    private fun compilePattern(regex: String): Pattern {
        return patternCache[regex] ?: Pattern.compile(regex).also {
            patternCache.put(regex, it)
        }
    }

    private fun matches(input: String, rules: Array<String>, start: Int): java.util.regex.Matcher? {
        var text = input
        var index = start
        while (true) {
            val matcher = compilePattern(rules[index]).matcher(text)
            if (!matcher.find()) return null
            if (++index == rules.size) return matcher
            text = buildString {
                do { append(matcher.group()) } while (matcher.find())
            }
        }
    }

    private fun java.util.regex.Matcher.captures() = List(groupCount() + 1) { group(it).orEmpty() }

    fun getElement(res: String, regs: Array<String>, index: Int = 0): List<String>? =
        matches(res, regs, index)?.captures()

    fun getElements(res: String, regs: Array<String>, index: Int = 0): List<List<String>> {
        val matcher = matches(res, regs, index) ?: return arrayListOf()
        val rows = ArrayList<List<String>>()
        do { rows.add(matcher.captures()) } while (matcher.find())
        return rows
    }
}
