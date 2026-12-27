package com.farfarfun.funread.model.analyzeRule

import androidx.annotation.Keep
import com.jayway.jsonpath.JsonPath
import com.jayway.jsonpath.ReadContext
import com.farfarfun.funread.utils.printOnDebug


@Keep
class AnalyzeByJSonPath(json: Any) {

    companion object {

        fun parse(json: Any): ReadContext {
            return when (json) {
                is ReadContext -> json
                is String -> JsonPath.parse(json) //JsonPath.parse<String>(json)
                else -> JsonPath.parse(json) //JsonPath.parse<Any>(json)
            }
        }
    }

    private val ctx = parse(json)

    private fun strings(rule: String): List<String> {
        val expanded = expandRule(rule, true, ::getString)
        if (expanded.isNotEmpty()) return listOf(expanded)
        return try {
            val value = ctx.read<Any>(rule)
            if (value is List<*>) value.map { it.toString() } else listOf(value.toString())
        } catch (e: Exception) {
            e.printOnDebug()
            emptyList()
        }
    }

    fun getString(rule: String): String? {
        if (rule.isEmpty()) return null
        return branchText(rule, code = true, read = ::getString) ?: strings(rule).joinToString("\n")
    }

    internal fun getStringList(rule: String): List<String> {
        if (rule.isEmpty()) return emptyList()
        return branches(rule, code = true, read = ::getStringList) ?: strings(rule)
    }

    internal fun getObject(rule: String): Any = ctx.read(rule)

    internal fun getList(rule: String): List<Any>? {
        if (rule.isEmpty()) return emptyList()
        branches(rule, code = true, read = ::getList)?.let { return it }
        return try {
            ctx.read<ArrayList<Any>>(rule)
        } catch (e: Exception) {
            e.printOnDebug()
            emptyList()
        }
    }
}
