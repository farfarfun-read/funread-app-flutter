package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.KF6Section
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun KF6Book.recordSections(): List<KF6Section> {
    val result = arrayListOf<KF6Section>()
    var start = 0
    var offset = 0
    var state = 0
    var tag = 0
    fun add(end: Int) {
        val href = "filepos:${start.toString().padStart(10, '0')}"
        val section = KF6Section(result.size, start, end, end - start, href)
        result.lastOrNull()?.next = section
        result.add(section)
    }
    for (index in 0 until palmdoc.numTextRecords) {
        val bytes = getTextRecord(index)
        val ranges = requireNotNull(NativeCore.mobiPageBreaks(bytes, offset, state, tag, AppPattern.unicodeSpaces))
        state = ranges[0]
        tag = ranges[1]
        for (i in 2 until ranges.size step 2) {
            add(ranges[i])
            start = ranges[i + 1]
        }
        offset += bytes.size
    }
    if (start > 0) add(offset)
    return result
}
