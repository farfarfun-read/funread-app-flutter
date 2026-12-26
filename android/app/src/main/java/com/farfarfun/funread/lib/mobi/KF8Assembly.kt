package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.Fragment
import com.farfarfun.funread.lib.mobi.entities.Skeleton
import com.farfarfun.funread.model.NativeCore

internal fun assemble(raw: ByteArray, skel: Skeleton, frags: List<Fragment>,
                     dropped: Int = 0, start: Int = 0, tail: Int = 0): ByteArray {
    val parts = IntArray(frags.size * 3)
    for ((i, frag) in frags.withIndex()) {
        val skip = if (i == 0) start else 0
        parts[3 * i] = frag.insertOffset - skel.offset - dropped - (start - skip)
        parts[3 * i + 1] = frag.offset + skip
        parts[3 * i + 2] = frag.length - skip - (if (i == frags.lastIndex) tail else 0)
    }
    return requireNotNull(NativeCore.kf8Section(raw, skel.length, parts)) { "Invalid KF8 fragments" }
}
