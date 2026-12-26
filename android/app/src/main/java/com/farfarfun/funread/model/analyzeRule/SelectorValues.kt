package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.NativeCore
import org.jsoup.nodes.TextNode

internal fun selectorText(nodes: List<TextNode>): String =
    checkNotNull(NativeCore.selectorText(Array(nodes.size) { nodes[it].text().toCharArray() })).concatToString()

internal fun selectorAttributes(values: List<String>, output: ArrayList<String>) {
    val indexes = checkNotNull(NativeCore.selectorAttributes(Array(values.size) { values[it].toCharArray() }))
    for (i in indexes) output.add(values[i])
}
