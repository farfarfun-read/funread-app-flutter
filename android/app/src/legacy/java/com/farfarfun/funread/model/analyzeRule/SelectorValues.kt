package com.farfarfun.funread.model.analyzeRule

import org.jsoup.nodes.TextNode

internal fun selectorText(nodes: List<TextNode>): String =
    nodes.map { node -> node.text().trim { it <= ' ' } }.filter { it.isNotEmpty() }.joinToString("\n")

internal fun selectorAttributes(values: List<String>, output: ArrayList<String>) {
    values.filterTo(linkedSetOf()) { it.isNotBlank() }.toCollection(output)
}
