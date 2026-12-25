package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.Fragment
import com.farfarfun.funread.lib.mobi.entities.Skeleton

internal fun assemble(raw: ByteArray, skel: Skeleton, frags: List<Fragment>,
                     dropped: Int = 0, start: Int = 0, tail: Int = 0): ByteArray {
    var droppedFragsLength = dropped
    val length = skel.length + frags.sumOf { it.length }
    val skeleton = ByteArray(length - start - tail)
    var leftBytes = skeleton.size
    raw.copyInto(skeleton, 0, 0, skel.length)
    leftBytes -= skel.length
    for ((i, frag) in frags.withIndex()) {
        val isFirstFrag = i == 0
        val isLastFrag = i == frags.lastIndex
        val insertOffset = frag.insertOffset - skel.offset - droppedFragsLength
        val offset = skel.length + frag.offset
        skeleton.copyInto(
            skeleton,
            insertOffset + frag.length -
                    (if (isFirstFrag) start else 0) -
                    (if (isLastFrag) tail else 0),
            insertOffset,
            skeleton.size - leftBytes
        )
        raw.copyInto(
            skeleton,
            insertOffset,
            offset + if (isFirstFrag) start else 0,
            offset + frag.length - if (isLastFrag) tail else 0
        )
        leftBytes -= frag.length -
                (if (isFirstFrag) start else 0) -
                (if (isLastFrag) tail else 0)
        if (isFirstFrag) {
            droppedFragsLength += start
        }
    }
    return skeleton
}
