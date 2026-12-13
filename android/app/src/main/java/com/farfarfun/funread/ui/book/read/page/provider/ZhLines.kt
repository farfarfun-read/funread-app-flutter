package com.farfarfun.funread.ui.book.read.page.provider

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import kotlin.math.roundToInt

internal fun columnEdges(
    words: List<String>, widths: List<Float>, start: Float, origin: Int, width: Int,
    asynchronous: Boolean, residual: Float = 0f
): FloatArray {
    if (NativeCore.available) {
        val spaces = ByteArray(words.size) { if (words[it] == " ") 1 else 0 }
        NativeCore.columnEdges(widths.toFloatArray(), spaces, start, residual, origin, width, asynchronous)
            ?.let { return it }
    }
    val count = words.count { it == " " }
    val edges = FloatArray(words.size + 2)
    val gap = when {
        count > 1 -> residual / count
        words.size > 1 -> residual / words.lastIndex
        else -> 0f
    }
    edges[if (count > 1) 0 else 1] = gap
    var x = start
    for (i in words.indices) {
        x += widths[i]
        if (i != words.lastIndex && (count <= 1 || words[i] == " ")) x += gap
        edges[i + 2] = x
    }
    if (words.isEmpty() || asynchronous && words.size < 2) return edges
    val size = if (asynchronous && words.last() == " ") words.lastIndex else words.size
    val end = origin + edges[size + 1]
    val limit = origin + width
    if (asynchronous) {
        val rounded = end.roundToInt()
        if (rounded <= limit) return edges
        val step = (rounded - limit) / size
        return edges + FloatArray(size) { (step * (it + 1)).toFloat() }
    }
    if (end <= limit) return edges
    val step = (end - limit) / size
    return edges + FloatArray(size) { step * (it + 1) }
}

internal fun TextLine.applyColumnShifts(edges: FloatArray, count: Int, asynchronous: Boolean) {
    val start = count + 2
    if (edges.size == start) return
    if (asynchronous) exceed = true
    val first = columns.size - count
    for (index in start until edges.size) {
        val column = columns[first + (index - start)]
        column.start -= edges[index]
        column.end -= edges[index]
    }
}

internal fun measuredClusters(
    text: String, widths: FloatArray, start: Int, splitJoiners: Boolean
): Pair<ArrayList<String>, ArrayList<Float>> {
    val ends = if (NativeCore.available) {
        NativeCore.clusterEnds(text.toCharArray(), widths, start, splitJoiners)
    } else null
    val count = ends?.size ?: text.length
    val words = ArrayList<String>(count)
    val sizes = ArrayList<Float>(count)
    var i = 0
    while (i < text.length) {
        val base = i
        sizes.add(widths[start + base])
        if (ends != null) {
            i = ends[words.size]
        } else {
            i++
            while (i < text.length && widths[start + i] == 0f) {
                if (splitJoiners && (text[i].code in 8203..8205 || text[i].code == 8288)) break
                i++
            }
        }
        words.add(text.substring(base, i))
    }
    return words to sizes
}

internal fun nativeZhLines(words: List<String>, widths: List<Float>, width: Int, chinese: Float, indent: Int): IntArray? {
    if (!NativeCore.available) return null
    val tokens = IntArray(words.size) {
        val word = words[it]
        if (word.length == 1) word[0].code else word.length.inv()
    }
    return NativeCore.zhLines(tokens, widths.toFloatArray(), width, chinese, indent)
}

internal class OriginalZhLines(
    words: List<String>, widths: List<Float>, width: Int, private val cnCharWidth: Float, indentSize: Int
) {
    companion object {
        private val postPanc = hashSetOf(
            "，", "。", "：", "？", "！", "、", "”", "’", "）", "》", "}",
            "】", ")", ">", "]", "}", ",", ".", "?", "!", ":", "」", "；", ";"
        )
        private val prePanc = hashSetOf("“", "（", "《", "【", "‘", "‘", "(", "<", "[", "{", "「")
    }

    private val defaultCapacity = 10
    var lineStart = IntArray(defaultCapacity)
    var lineWidth = FloatArray(defaultCapacity)
    var lineCount = 0
    enum class BreakMod { NORMAL, BREAK_ONE_CHAR, BREAK_MORE_CHAR, CPS_1, CPS_2, CPS_3, }
    init {
        var line = 0
        var lineW = 0f
        var cwPre = 0f
        var length = 0
        words.forEachIndexed { index, s ->
            val cw = widths[index]
            var breakMod: BreakMod
            var breakLine = false
            lineW += cw
            var offset = 0f
            var breakCharCnt = 0

            if (lineW > width) {
                /*禁止在行尾的标点处理*/
                breakMod = if (index >= 1 && isPrePanc(words[index - 1])) {
                    if (index >= 2 && isPrePanc(words[index - 2])) BreakMod.CPS_2//如果后面还有一个禁首标点则异常
                    else BreakMod.BREAK_ONE_CHAR //无异常场景
                }
                /*禁止在行首的标点处理*/
                else if (isPostPanc(words[index])) {
                    if (index >= 1 && isPostPanc(words[index - 1])) BreakMod.CPS_1//如果后面还有一个禁首标点则异常，不过三个连续行尾标点的用法不通用
                    else if (index >= 2 && isPrePanc(words[index - 2])) BreakMod.CPS_3//如果后面还有一个禁首标点则异常
                    else BreakMod.BREAK_ONE_CHAR //无异常场景
                } else {
                    BreakMod.NORMAL //无异常场景
                }

                /*判断上述逻辑解决不了的特殊情况*/
                var reCheck = false
                var breakIndex = 0
                if (breakMod == BreakMod.CPS_1 &&
                    (inCompressible(widths[index]) || inCompressible(widths[index - 1]))
                ) reCheck = true
                if (breakMod == BreakMod.CPS_2 &&
                    (inCompressible(widths[index - 1]) || inCompressible(widths[index - 2]))
                ) reCheck = true
                if (breakMod == BreakMod.CPS_3 &&
                    (inCompressible(widths[index]) || inCompressible(widths[index - 2]))
                ) reCheck = true
                if (breakMod > BreakMod.BREAK_MORE_CHAR
                    && index < words.lastIndex && isPostPanc(words[index + 1])
                ) reCheck = true

                /*特殊标点使用难保证显示效果，所以不考虑间隔，直接查找到能满足条件的分割字*/
                var breakLength = 0
                if (reCheck && index > 2) {
                    val startPos = if (line == 0) indentSize else lineStart[line]
                    breakMod = BreakMod.NORMAL
                    for (i in (index) downTo 1 + startPos) {
                        if (i == index) {
                            breakIndex = 0
                            cwPre = 0f
                        } else {
                            breakIndex++
                            breakLength += words[i].length
                            cwPre += widths[i]
                        }
                        if (!isPostPanc(words[i]) && !isPrePanc(words[i - 1])) {
                            breakMod = BreakMod.BREAK_MORE_CHAR
                            break
                        }
                    }
                }

                when (breakMod) {
                    BreakMod.NORMAL -> {//模式0 正常断行
                        offset = cw
                        lineStart[line + 1] = length
                        breakCharCnt = 1
                    }

                    BreakMod.BREAK_ONE_CHAR -> {//模式1 当前行下移一个字
                        offset = cw + cwPre
                        lineStart[line + 1] = length - words[index - 1].length
                        breakCharCnt = 2
                    }

                    BreakMod.BREAK_MORE_CHAR -> {//模式2 当前行下移多个字
                        offset = cw + cwPre
                        lineStart[line + 1] = length - breakLength
                        breakCharCnt = breakIndex + 1
                    }

                    BreakMod.CPS_1 -> {//模式3 两个后置标点压缩
                        offset = 0f
                        lineStart[line + 1] = length + s.length
                        breakCharCnt = 0
                    }

                    BreakMod.CPS_2 -> { //模式4 前置标点压缩+前置标点压缩+字
                        offset = 0f
                        lineStart[line + 1] = length + s.length
                        breakCharCnt = 0
                    }

                    BreakMod.CPS_3 -> {//模式5 前置标点压缩+字+后置标点压缩
                        offset = 0f
                        lineStart[line + 1] = length + s.length
                        breakCharCnt = 0
                    }
                }
                breakLine = true
            }

            /*当前行写满情况下的断行*/
            if (breakLine) {
                lineWidth[line] = lineW - offset
                lineW = offset
                addLineArray(++line)
            }
            /*已到最后一个字符*/
            if ((words.lastIndex) == index) {
                if (!breakLine) {
                    offset = 0f
                    lineStart[line + 1] = length + s.length
                    lineWidth[line] = lineW - offset
                    lineW = offset
                    addLineArray(++line)
                }
                /*写满断行、段落末尾、且需要下移字符，这种特殊情况下要额外多一行*/
                else if (breakCharCnt > 0) {
                    lineStart[line + 1] = lineStart[line] + breakCharCnt
                    lineWidth[line] = lineW
                    addLineArray(++line)
                }
            }
            length += s.length
            cwPre = cw
        }

        lineCount = line

    }

    private fun addLineArray(line: Int) {
        if (lineStart.size <= line + 1) {
            lineStart = lineStart.copyOf(line + defaultCapacity)
            lineWidth = lineWidth.copyOf(line + defaultCapacity)
        }
    }

    private fun isPostPanc(string: String): Boolean {
        return postPanc.contains(string)
    }

    private fun isPrePanc(string: String): Boolean {
        return prePanc.contains(string)
    }

    private fun inCompressible(width: Float): Boolean {
        return width < cnCharWidth
    }

}
