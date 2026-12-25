package com.farfarfun.funread.api

private val chnMap: HashMap<Char, Int>
    get() {
        val map = HashMap<Char, Int>()
        var cnStr = "零一二三四五六七八九十"
        var c = cnStr.toCharArray()
        for (i in 0..10) {
            map[c[i]] = i
        }
        cnStr = "〇壹贰叁肆伍陆柒捌玖拾"
        c = cnStr.toCharArray()
        for (i in 0..10) {
            map[c[i]] = i
        }
        map['两'] = 2
        map['百'] = 100
        map['佰'] = 100
        map['千'] = 1000
        map['仟'] = 1000
        map['万'] = 10000
        map['亿'] = 100000000
        return map
    }

private val ChnMap = chnMap

internal fun originalChineseNumber(chNum: String): Int {
    var result = 0
    var tmp = 0
    var billion = 0
    val cn = chNum.toCharArray()

    // "一零二五" 形式
    if (cn.size > 1 && chNum.matches("^[〇零一二三四五六七八九壹贰叁肆伍陆柒捌玖]$".toRegex())) {
        for (i in cn.indices) {
            cn[i] = (48 + ChnMap[cn[i]]!!).toChar()
        }
        return Integer.parseInt(String(cn))
    }

    // "一千零二十五", "一千二" 形式
    return kotlin.runCatching {
        for (i in cn.indices) {
            val tmpNum = ChnMap[cn[i]]!!
            when {
                tmpNum == 100000000 -> {
                    result += tmp
                    result *= tmpNum
                    billion = billion * 100000000 + result
                    result = 0
                    tmp = 0
                }

                tmpNum == 10000 -> {
                    result += tmp
                    result *= tmpNum
                    tmp = 0
                }

                tmpNum >= 10 -> {
                    if (tmp == 0)
                        tmp = 1
                    result += tmpNum * tmp
                    tmp = 0
                }

                else -> {
                    tmp = if (i >= 2 && i == cn.size - 1 && ChnMap[cn[i - 1]]!! > 10)
                        tmpNum * ChnMap[cn[i - 1]]!! / 10
                    else
                        tmp * 10 + tmpNum
                }
            }
        }
        result += tmp + billion
        result
    }.getOrDefault(-1)
}
