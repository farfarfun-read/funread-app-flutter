package com.farfarfun.funread.help

import com.farfarfun.funread.model.NativeCore

// Escape unpaired UTF-16 units before crossing a UTF-8 boundary, including the marker itself.
private val surrogate = Regex("[\\p{Cs}\uE000]")
private val escaped = Regex("\uE000[\uE000-\uE800]")

internal fun String.escapeRuleUnits() = surrogate.replace(this) { "\uE000" + (it.value[0] + 0x800) }
internal fun String.restoreRuleUnits() = escaped.replace(this) { (it.value[1] - 0x800).toString() }

// Android ICU and the host JDK disagree about which non-ASCII characters match \w.
private val imageClass = Regex("""img\.([-\w]+)""")

internal fun imageClasses(fields: Sequence<String>) = fields
    .filter { "img." in it }
    .flatMap { imageClass.findAll(it) }
    .map { it.groupValues[1] }
    .filter { name -> name.any { it.code > 127 } }
    .toSet()

object RuleComplete {
    /** 补全简单规则，类型 1 为文字，2 为链接，3 为图片。 */
    fun autoComplete(rules: String?, preRule: String? = null, type: Int = 1): String? {
        if (rules.isNullOrEmpty()) return rules
        val classes = imageClasses(sequenceOf(rules)).joinToString(" ")
        return checkNotNull(NativeCore.completeRule(
            rules.escapeRuleUnits().toCharArray(), preRule.orEmpty().escapeRuleUnits().toCharArray(),
            type, classes.toCharArray()
        )).restoreRuleUnits()
    }
}
