package com.farfarfun.funread

import org.jsoup.nodes.Element
import org.jsoup.select.Collector
import org.jsoup.select.Elements
import org.jsoup.select.Evaluator

// v1.3.1 selector, for differential tests only.
private val nullSet = setOf(null)

@Suppress("UNCHECKED_CAST")
internal class OriginalSelector(
    var split: Char = '.',
    var beforeRule: String = "",
    val indexDefault: MutableList<Int> = mutableListOf(),
    val indexes: MutableList<Any> = mutableListOf()
) {
    /**
     * 获取Elements按照一个规则
     */
    fun getElementsSingle(temp: Element, rule: String): Elements {

        findIndexSet(rule) //执行索引列表处理器

        /**
         * 获取所有元素
         * */
        var elements =
            if (beforeRule.isEmpty()) temp.children() //允许索引直接作为根元素，此时前置规则为空，效果与children相同
            else {
                val rules = beforeRule.split(".")
                when (rules[0]) {
                    "children" -> temp.children() //允许索引直接作为根元素，此时前置规则为空，效果与children相同
                    "class" -> temp.getElementsByClass(rules[1])
                    "tag" -> temp.getElementsByTag(rules[1])
                    "id" -> Collector.collect(Evaluator.Id(rules[1]), temp)
                    "text" -> temp.getElementsContainingOwnText(rules[1])
                    else -> temp.select(beforeRule)
                }
            }

        val len = elements.size
        val lastIndexes = (indexDefault.size - 1).takeIf { it != -1 } ?: (indexes.size - 1)
        val indexSet = mutableSetOf<Int>()

        /**
         * 获取无重且不越界的索引集合
         * */
        if (indexes.isEmpty()) for (ix in lastIndexes downTo 0) { //indexes为空，表明是非[]式索引，集合是逆向遍历插入的，所以这里也逆向遍历，好还原顺序

            val it = indexDefault[ix]
            if (it in 0 until len) indexSet.add(it) //将正数不越界的索引添加到集合
            else if (it < 0 && len >= -it) indexSet.add(it + len) //将负数不越界的索引添加到集合

        } else for (ix in lastIndexes downTo 0) { //indexes不空，表明是[]式索引，集合是逆向遍历插入的，所以这里也逆向遍历，好还原顺序

            if (indexes[ix] is Triple<*, *, *>) { //区间
                val (startX, endX, stepX) = indexes[ix] as Triple<Int?, Int?, Int> //还原储存时的类型

                var start = startX ?: 0 // 左端省略表示0
                if (start < 0) start += len // 将负索引转正

                var end = endX ?: (len - 1) // 右端省略表示 len - 1
                if (end < 0) end += len // 将负索引转正

                if ((start < 0 && end < 0) || (start >= len && end >= len)) {
                    // start 和 end 同侧左右端越界，无效索引
                    continue
                }

                if (start >= len) start = len - 1 // 右端越界，设置为最大索引
                else if (start < 0) start = 0 // 左端越界，设置为最小索引

                if (end >= len) end = len - 1 // 右端越界，设置为最大索引
                else if (end < 0) end = 0 // 左端越界，设置为最小索引

                if (start == end || stepX >= len) { //两端相同，区间里只有一个数。或间隔过大，区间实际上仅有首位

                    indexSet.add(start)
                    continue

                }

                val step =
                    if (stepX > 0) stepX else if (-stepX < len) stepX + len else 1 //最小正数间隔为1

                //将区间展开到集合中,允许列表反向。
                indexSet.addAll(if (end > start) start..end step step else start downTo end step step)

            } else {//单个索引

                val it = indexes[ix] as Int //还原储存时的类型

                if (it in 0 until len) indexSet.add(it) //将正数不越界的索引添加到集合
                else if (it < 0 && len >= -it) indexSet.add(it + len) //将负数不越界的索引添加到集合

            }

        }

        /**
         * 根据索引集合筛选元素
         * */
        if (split == '!') { //排除

            for (pcInt in indexSet) elements[pcInt] = null

            elements.removeAll(nullSet) //测试过，这样就行

        } else if (split == '.') { //选择

            val es = Elements()

            for (pcInt in indexSet) es.add(elements[pcInt])

            elements = es

        }

        return elements //返回筛选结果

    }

    private fun findIndexSet(rule: String) {

        val rus = rule.trim { it <= ' ' }

        var len = rus.length
        var curInt: Int? //当前数字
        var curMinus = false //当前数字是否为负
        val curList = mutableListOf<Int?>() //当前数字区间
        var l = "" //暂存数字字符串

        val head = rus.last() == ']' //是否为常规索引写法

        if (head) { //常规索引写法[index...]

            len-- //跳过尾部']'

            while (len-- >= 0) { //逆向遍历,可以无前置规则

                var rl = rus[len]
                if (rl == ' ') continue //跳过空格

                if (rl in '0'..'9') l = rl + l //将数值累接入临时字串中，遇到分界符才取出
                else if (rl == '-') curMinus = true
                else {

                    curInt =
                        if (l.isEmpty()) null else if (curMinus) -l.toInt() else l.toInt() //当前数字

                    when (rl) {

                        ':' -> curList.add(curInt) //区间右端或区间间隔

                        else -> {

                            //为保证查找顺序，区间和单个索引都添加到同一集合
                            if (curList.isEmpty()) {

                                if (curInt == null) break //是jsoup选择器而非索引列表，跳出

                                indexes.add(curInt)
                            } else {

                                //列表最后压入的是区间右端，若列表有两位则最先压入的是间隔
                                indexes.add(
                                    Triple(
                                        curInt,
                                        curList.last(),
                                        if (curList.size == 2) curList.first() else 1
                                    )
                                )

                                curList.clear() //重置临时列表，避免影响到下个区间的处理

                            }

                            if (rl == '!') {
                                split = '!'
                                do {
                                    rl = rus[--len]
                                } while (len > 0 && rl == ' ')//跳过所有空格
                            }

                            if (rl == '[') {
                                beforeRule = rus.substring(0, len) //遇到索引边界，返回结果
                                return
                            }

                            if (rl != ',') break //非索引结构，跳出

                        }
                    }

                    l = "" //清空
                    curMinus = false //重置
                }
            }
        } else while (len-- >= 0) { //阅读原本写法，逆向遍历,可以无前置规则

            val rl = rus[len]
            if (rl == ' ') continue //跳过空格

            if (rl in '0'..'9') l = rl + l //将数值累接入临时字串中，遇到分界符才取出
            else if (rl == '-') curMinus = true
            else {

                if (rl == '!' || rl == '.' || rl == ':') { //分隔符或起始符

                    indexDefault.add(if (curMinus) -l.toInt() else l.toInt()) // 当前数字追加到列表

                    if (rl != ':') { //rl == '!'  || rl == '.'
                        split = rl
                        beforeRule = rus.substring(0, len)
                        return
                    }

                } else break //非索引结构，跳出循环

                l = "" //清空
                curMinus = false //重置
            }
        }

        split = ' '
        beforeRule = rus
    }
}
