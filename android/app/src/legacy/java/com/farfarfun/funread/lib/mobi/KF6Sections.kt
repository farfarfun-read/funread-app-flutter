package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.KF6Section
import java.nio.CharBuffer

internal fun KF6Book.recordSections(): List<KF6Section> {
    val sections = arrayListOf<KF6Section>()
    val pattern = KF6Book.mbpPagebreakRegex.toPattern()
    val inputStream = getTextRecordInputStream()
    val available = inputStream.available()
    val reader = inputStream.reader(Charsets.ISO_8859_1)
    var buffer = CharBuffer.allocate(4096)
    reader.read(buffer)
    buffer.flip()
    val matcher = pattern.matcher(buffer)
    var droppedOffset = 0
    var nextStart = 0
    var position = 0
    while (true) {
        if (!matcher.find()) {
            buffer.position(position)
            if (buffer.limit() == buffer.capacity()) {
                if (position > 0) {
                    buffer.compact()
                } else {
                    val newBuf = CharBuffer.allocate(buffer.capacity() * 2)
                    newBuf.put(buffer)
                    buffer = newBuf
                }
                droppedOffset += position
                position = 0
            }
            if (reader.read(buffer) == -1) {
                break
            }
            buffer.flip()
            matcher.reset(buffer)
        } else {
            val last = sections.lastOrNull()
            val index = sections.size
            val start = nextStart
            val end = matcher.start() + droppedOffset
            nextStart = matcher.end() + droppedOffset
            position = matcher.end()
            val length = end - start
            val href = "filepos:${start.toString().padStart(10, '0')}"
            val section = KF6Section(index, start, end, length, href)
            last?.next = section
            sections.add(section)
        }
    }
    if (nextStart > 0) {
        val last = sections.lastOrNull()
        val index = sections.size
        val start = nextStart
        val length = available - start
        val href = "filepos:${start.toString().padStart(10, '0')}"
        val section = KF6Section(index, start, available, length, href)
        last?.next = section
        sections.add(section)
    }
    return sections
}
