package com.farfarfun.funread.lib.mobi

import android.util.SparseArray
import com.farfarfun.funread.lib.mobi.entities.IndexData
import com.farfarfun.funread.lib.mobi.entities.IndexEntry
import com.farfarfun.funread.lib.mobi.entities.IndexTag
import com.farfarfun.funread.lib.mobi.entities.IndxHeader
import com.farfarfun.funread.lib.mobi.entities.Ptagx
import com.farfarfun.funread.lib.mobi.entities.TagxHeader
import com.farfarfun.funread.lib.mobi.entities.TagxTag
import com.farfarfun.funread.lib.mobi.utils.and
import com.farfarfun.funread.lib.mobi.utils.readString
import com.farfarfun.funread.lib.mobi.utils.readUInt16Array
import com.farfarfun.funread.lib.mobi.utils.readUInt32
import com.farfarfun.funread.lib.mobi.utils.readUInt8
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

internal fun removeTrailingEntries(byteArray: ByteArray, trailingFlags: Int): ByteArray {
    if (trailingFlags == 0) return byteArray
    val multibyte = trailingFlags and 1 != 0
    val numTrailingEntries = (trailingFlags shr 1).countOneBits()
    val lastIndex = byteArray.lastIndex
    var extraSize = 0
    for (i in 0..<numTrailingEntries) {
        var value = 0
        for (j in max(0, lastIndex - 4 - extraSize)..max(0, lastIndex - extraSize)) {
            val byte = byteArray[j]
            if (byte and 0b1000_0000 != 0) {
                value = 0
            }
            value = (value shl 7) or (byte and 0b111_1111)
        }
        extraSize += value
    }
    if (multibyte) {
        val byte = byteArray[byteArray.lastIndex - extraSize]
        extraSize += (byte and 0b11) + 1
    }
    return byteArray.copyOfRange(0, byteArray.size - extraSize)
}

internal fun MobiBook.parseIndex(indxIndex: Int): IndexData {
    val indxRecord = getRecord(indxIndex)
    val indx = readIndxHeader(indxRecord)
    indxRecord.position(indx.length)
    val tagxBuffer = indxRecord.slice()
    val tagx = readTagxHeader(tagxBuffer)
    val tagTable by lazy { readTagxTags(tagx, tagxBuffer) }
    val cncx = readCncx(indxIndex, indx)

    val table = arrayListOf<IndexEntry>()

    for (i in 0..<indx.numRecords) {
        val indxBuffer = getRecord(indxIndex + 1 + i)
        val indxHeader = readIndxHeader(indxBuffer)
        val idxt = readIdxt(indxBuffer, indxHeader)
        for (j in 0..<indxHeader.numRecords) {
            val idxtOffset = idxt[j]
            val entry = readIndexEntry(indxBuffer, tagx, tagTable, idxtOffset)
            table.add(entry)
        }
    }

    return IndexData(table, cncx)
}

private fun readIndexEntry(
    indxBuffer: ByteBuffer,
    tagx: TagxHeader,
    tagTable: List<TagxTag>,
    idxtOffset: Int
): IndexEntry {
    val array = indxBuffer.array()

    val len = indxBuffer.readUInt8(idxtOffset)
    val label = indxBuffer.readString(idxtOffset + 1, len)

    val ptagxs = arrayListOf<Ptagx>()
    val startPos = idxtOffset + 1 + len
    var controlByteIndex = 0
    var pos = startPos + tagx.numControlBytes

    for (tag in tagTable) {
        if (tag.controlByte == 1) {
            controlByteIndex++
            continue
        }
        val offset = startPos + controlByteIndex
        var value = indxBuffer.readUInt8(offset) and tag.bitmask
        if (value == tag.bitmask) {
            if (tag.bitmask.countOneBits() > 1) {
                var v = 0
                for (a in pos..<min(pos + 4, array.size)) {
                    val byte = array[a]
                    v = (v shl 7) or (byte and 0b111_1111)
                    pos++
                    if (byte and 0b1000_0000 != 0) break
                }
                ptagxs.add(Ptagx(tag.tag, tag.numValues, null, v))
            } else {
                ptagxs.add(Ptagx(tag.tag, tag.numValues, 1, null))
            }
        } else {
            var mask = tag.bitmask
            while ((mask and 1) == 0) {
                mask = mask shr 1
                value = value shr 1
            }
            ptagxs.add(Ptagx(tag.tag, tag.numValues, value, null))
        }
    }

    val tags = arrayListOf<IndexTag>()
    val tagMap = SparseArray<IndexTag>()

    for (ptagx in ptagxs) {
        val values = arrayListOf<Int>()
        if (ptagx.valueCount != null) {
            repeat(ptagx.valueCount * ptagx.tagValueCount) {
                var v = 0
                for (a in pos..<min(pos + 4, array.size)) {
                    val byte = array[a]
                    v = (v shl 7) or (byte and 0b111_1111)
                    pos++
                    if (byte and 0b1000_0000 != 0) break
                }
                values.add(v)
            }
        } else {
            var count = 0
            while (count < ptagx.valueBytes!!) {
                check(pos < array.size) { "Truncated INDX tag values" }
                var v = 0
                for (a in pos..<min(pos + 4, array.size)) {
                    val byte = array[a]
                    v = (v shl 7) or (byte and 0b111_1111)
                    pos++
                    count++
                    if (byte and 0b1000_0000 != 0) break
                }
                values.add(v)
            }
        }
        val tag = IndexTag(ptagx.tag, values)
        tags.add(tag)
        tagMap[tag.tagId] = tag
    }

    return IndexEntry(label, tags, tagMap)
}

private fun readIdxt(buffer: ByteBuffer, indxHeader: IndxHeader): IntArray {
    return buffer.readUInt16Array(indxHeader.idxt + 4, indxHeader.numRecords)
}

private fun readTagxTags(tagx: TagxHeader, tagxBuffer: ByteBuffer): List<TagxTag> {
    val numTags = (tagx.length - 12) / 4
    val tags = arrayListOf<TagxTag>()
    tagxBuffer.position(12)
    for (i in 0..<numTags) {
        val tag = tagxBuffer.readUInt8()
        val numValues = tagxBuffer.readUInt8()
        val bitmask = tagxBuffer.readUInt8()
        val controlByte = tagxBuffer.readUInt8()
        tags.add(TagxTag(tag, numValues, bitmask, controlByte))
    }
    return tags
}

private fun MobiBook.readCncx(indxIndex: Int, indx: IndxHeader): SparseArray<String> {
    val cncx = SparseArray<String>()
    for (i in 0..<indx.numCncx) {
        val cncxRecordOffset = i * 0x10000
        val record = getRecord(indxIndex + indx.numRecords + i + 1)
        val array = record.array()
        var pos = 0
        while (pos < array.size) {
            val index = pos
            var value = 0
            var length = 0
            for (a in pos..<min(pos + 4, array.size)) {
                val byte = array[a]
                value = (value shl 7) or (byte and 0b111_1111)
                length++
                if (byte and 0b1000_0000 != 0) break
            }
            pos += length
            val result = record.readString(pos, value, charset)
            pos += value
            cncx[cncxRecordOffset + index] = result
        }
    }

    return cncx
}

private fun readIndxHeader(indx: ByteBuffer): IndxHeader {
    val magic = indx.readString(0, 4)
    if (magic != "INDX") {
        error("Invalid INDX record")
    }
    val length = indx.readUInt32(4)
    val type = indx.readUInt32(8)
    val idxt = indx.readUInt32(20)
    val numRecords = indx.readUInt32(24)
    val encoding = indx.readUInt32(28)
    val language = indx.readUInt32(32)
    val total = indx.readUInt32(36)
    val ordt = indx.readUInt32(40)
    val ligt = indx.readUInt32(44)
    val numLigt = indx.readUInt32(48)
    val numCncx = indx.readUInt32(52)

    return IndxHeader(
        magic, length, type, idxt, numRecords, encoding, language, total, ordt,
        ligt, numLigt, numCncx
    )
}

private fun readTagxHeader(buffer: ByteBuffer): TagxHeader {
    val magic = buffer.readString(0, 4)
    if (magic != "TAGX") {
        error("Invalid INDX record")
    }
    val length = buffer.readUInt32(4)
    val numControlBytes = buffer.readUInt32(8)

    return TagxHeader(magic, length, numControlBytes)
}

internal fun pdbOffsets(buffer: ByteBuffer) = IntArray(buffer.limit() / 8) { buffer.readUInt32(it * 8) }
