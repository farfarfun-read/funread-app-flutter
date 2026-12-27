package com.farfarfun.funread.model.analyzeRule

import android.text.TextUtils
import androidx.annotation.Keep
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser
import org.jsoup.select.Elements
import org.seimicrawler.xpath.JXDocument
import org.seimicrawler.xpath.JXNode

@Keep
class AnalyzeByXPath(doc: Any) {
    private val jxNode: Any = parse(doc)

    private fun parse(doc: Any): Any {
        return when (doc) {
            is JXNode -> if (doc.isElement) doc else strToJXDocument(doc.toString())
            is Document -> JXDocument.create(doc)
            is Element -> JXDocument.create(Elements(doc))
            is Elements -> JXDocument.create(doc)
            else -> strToJXDocument(doc.toString())
        }
    }

    private fun strToJXDocument(html: String): JXDocument {
        var html1 = html
        if (html1.endsWith("</td>")) {
            html1 = "<tr>${html1}</tr>"
        }
        if (html1.endsWith("</tr>") || html1.endsWith("</tbody>")) {
            html1 = "<table>${html1}</table>"
        }
        kotlin.runCatching {
            if (html1.trim().startsWith("<?xml", true)) {
                return JXDocument.create(Jsoup.parse(html1, Parser.xmlParser()))
            }
        }
        return JXDocument.create(html1)
    }

    private fun getResult(xPath: String): List<JXNode>? {
        val node = jxNode
        return if (node is JXNode) {
            node.sel(xPath)
        } else {
            (node as JXDocument).selN(xPath)
        }
    }

    internal fun getElements(xPath: String): List<JXNode>? {
        if (xPath.isEmpty()) return null
        return branches(xPath, read = ::getElements) ?: getResult(xPath)
    }

    internal fun getStringList(xPath: String): List<String> =
        branches(xPath, read = ::getStringList) ?: getResult(xPath).orEmpty().map { it.asString() }

    fun getString(rule: String): String? =
        branchText(rule, read = ::getString) ?: getResult(rule)?.let { TextUtils.join("\n", it) }
}
