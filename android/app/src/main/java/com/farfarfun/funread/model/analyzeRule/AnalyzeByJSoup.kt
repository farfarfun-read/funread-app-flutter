package com.farfarfun.funread.model.analyzeRule

import androidx.annotation.Keep
import com.farfarfun.funread.model.NativeCore
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser
import org.jsoup.select.Collector
import org.jsoup.select.Elements
import org.jsoup.select.Evaluator
import org.seimicrawler.xpath.JXNode

/**
 * Created by GKF on 2018/1/25.
 * 书源规则解析
 */
@Keep
class AnalyzeByJSoup(doc: Any) {

    private val element: Element = parse(doc)

    private fun parse(doc: Any): Element {
        if (doc is Element) {
            return doc
        }
        if (doc is JXNode) {
            return if (doc.isElement) doc.asElement() else Jsoup.parse(doc.toString())
        }
        kotlin.runCatching {
            if (doc.toString().startsWith("<?xml", true)) {
                return Jsoup.parse(doc.toString(), Parser.xmlParser())
            }
        }
        return Jsoup.parse(doc.toString())
    }

    /**
     * 获取列表
     */
    internal fun getElements(rule: String) = getElements(element, rule)

    internal fun getString(ruleStr: String): String? =
        getStringList(ruleStr).takeIf { it.isNotEmpty() }?.joinToString("\n")

    internal fun getString0(ruleStr: String) = getStringList(ruleStr).firstOrNull().orEmpty()

    internal fun getStringList(ruleStr: String): List<String> {
        if (ruleStr.isEmpty()) return emptyList()
        val source = SourceRule(ruleStr)
        val rule = source.elementsRule
        if (rule.isEmpty()) return listOf(element.data() ?: "")
        fun read(part: String): List<String>? {
            if (!source.isCss) return getResultList(part)
            val last = part.lastIndexOf('@')
            return getResultLast(element.select(part.substring(0, last)), part.substring(last + 1))
        }
        return branches(rule, read = ::read) ?: read(rule).orEmpty()
    }

    private fun getElements(temp: Element, rule: String): Elements {
        if (rule.isEmpty()) return Elements()
        val source = SourceRule(rule)
        fun read(part: String): Elements {
            if (source.isCss) return temp.select(part)
            val steps = selectorSteps(part)
            if (steps.size == 1) return selectElements(temp, part)
            var elements = Elements(temp)
            for (step in steps) elements = elements.flatMapTo(Elements()) { getElements(it, step) }
            return elements
        }
        val parts = branches(source.elementsRule, keepEmpty = true, read = ::read)
        return if (parts == null) read(source.elementsRule) else Elements(parts)
    }

    /**
     * 获取内容列表
     */
    private fun getResultList(ruleStr: String): ArrayList<String>? {

        if (ruleStr.isEmpty()) return null

        var elements = Elements()

        elements.add(element)

        val rules = selectorSteps(ruleStr)
        val last = rules.size - 1
        for (i in 0 until last) {
            val es = Elements()
            for (elt in elements) {
                es.addAll(selectElements(elt, rules[i]))
            }
            elements.clear()
            elements = es
        }
        return if (elements.isEmpty()) null else getResultLast(elements, rules[last])
    }

    /**
     * 根据最后一个规则获取内容
     */
    private fun getResultLast(elements: Elements, lastRule: String): ArrayList<String> {
        val textS = ArrayList<String>()
        when (lastRule) {
            "text" -> for (element in elements) {
                val text = element.text()
                if (text.isNotEmpty()) {
                    textS.add(text)
                }
            }

            "textNodes" -> for (element in elements) {
                val text = selectorText(element.textNodes())
                if (text.isNotEmpty()) textS.add(text)
            }

            "ownText" -> for (element in elements) {
                val text = element.ownText()
                if (text.isNotEmpty()) {
                    textS.add(text)
                }
            }

            "html" -> {
                elements.select("script").remove()
                elements.select("style").remove()
                val html = elements.outerHtml()
                if (html.isNotEmpty()) {
                    textS.add(html)
                }
            }

            "all" -> textS.add(elements.outerHtml())
            else -> {
                val values = elements.map { it.attr(lastRule) }
                selectorAttributes(values, textS)
            }
        }
        return textS
    }

    internal inner class SourceRule(ruleStr: String) {
        var isCss = false
        var elementsRule: String = if (ruleStr.startsWith("@CSS:", true)) {
            isCss = true
            ruleStr.substring(5).trim { it <= ' ' }
        } else {
            ruleStr
        }
    }

}

internal fun selectElements(root: Element, input: String): Elements {
    val rule = input.trim { it <= ' ' }
    val specs = checkNotNull(NativeCore.selectorSpecs(rule.toCharArray()))
    val prefix = rule.take(specs[0])
    val parts = prefix.split('.', limit = 3)
    val elements = when (parts[0]) {
        "children" -> root.children()
        "class" -> root.getElementsByClass(parts[1])
        "tag" -> root.getElementsByTag(parts[1])
        "id" -> Collector.collect(Evaluator.Id(parts[1]), root)
        "text" -> root.getElementsContainingOwnText(parts[1])
        else -> if (prefix.isEmpty()) root.children() else root.select(prefix)
    }
    if (specs[1] == ' '.code) return elements
    val selected = checkNotNull(NativeCore.selectorIndexes(elements.size, specs))
    return selected.mapTo(Elements()) { elements[it] }
}
