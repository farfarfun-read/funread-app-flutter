package com.farfarfun.funread.lib.mobi

import android.util.SparseArray
import java.nio.ByteBuffer
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.lib.mobi.entities.IndexData
import com.farfarfun.funread.lib.mobi.entities.IndexEntry
import com.farfarfun.funread.lib.mobi.entities.IndexTag
import com.farfarfun.funread.lib.mobi.utils.readString
import com.farfarfun.funread.lib.mobi.utils.readUInt8

internal fun removeTrailingEntries(byteArray: ByteArray, trailingFlags: Int): ByteArray {
    if (trailingFlags == 0) return byteArray
    val end = NativeCore.mobiContentEnd(byteArray, trailingFlags)
    require(end in 0..byteArray.size) { "Invalid MOBI trailing entries" }
    return byteArray.copyOf(end)
}

internal fun MobiBook.parseIndex(indxIndex: Int): IndexData {
    val root = getRecord(indxIndex).array()
    val header = requireNotNull(NativeCore.mobiIndexHeader(root)) { "Invalid INDX/TAGX header" }
    val definitions = root.copyOfRange(header[3], header[4])
    val cncx = SparseArray<String>()
    repeat(header[1]) { i ->
        val array = getRecord(indxIndex + header[0] + i + 1).array()
        val entries = requireNotNull(NativeCore.mobiCncx(array)) { "Invalid CNCX record" }
        for (j in entries.indices step 3) {
            cncx[i * 0x10000 + entries[j]] = String(array, entries[j + 1], entries[j + 2], charset)
        }
    }
    val table = arrayListOf<IndexEntry>()
    repeat(header[0]) { i ->
        val buffer = getRecord(indxIndex + 1 + i)
        val fields = requireNotNull(NativeCore.mobiIndex(buffer.array(), definitions, header[2])) {
            "Invalid INDX record"
        }
        var pos = 0
        while (pos < fields.size) {
            val offset = fields[pos++]
            val label = buffer.readString(offset + 1, buffer.readUInt8(offset))
            val tagMap = SparseArray<IndexTag>()
            val tags = List(fields[pos++]) {
                val id = fields[pos++]
                val values = List(fields[pos++]) { fields[pos++] }
                IndexTag(id, values).also { tag -> tagMap[id] = tag }
            }
            table.add(IndexEntry(label, tags, tagMap))
        }
    }
    return IndexData(table, cncx)
}

internal fun pdbOffsets(buffer: ByteBuffer) = requireNotNull(NativeCore.pdbOffsets(buffer.array()))
