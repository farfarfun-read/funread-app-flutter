package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.ExthRecordType
import com.farfarfun.funread.lib.mobi.entities.KF8Header
import com.farfarfun.funread.lib.mobi.entities.MobiEntryHeaders
import com.farfarfun.funread.lib.mobi.entities.MobiHeader
import com.farfarfun.funread.lib.mobi.entities.PalmDocHeader
import com.farfarfun.funread.lib.mobi.utils.readString
import com.farfarfun.funread.lib.mobi.utils.readUInt16
import com.farfarfun.funread.lib.mobi.utils.readUInt32
import com.farfarfun.funread.lib.mobi.utils.readUInt8
import java.nio.ByteBuffer
import java.nio.charset.Charset

internal fun MobiReader.readOriginalHeaders(buffer: ByteBuffer): MobiEntryHeaders {
    val palmDocHeader = readPalmDocHeader(buffer)
    val mobiHeader = readMobiHeader(buffer)
    val exth = if (mobiHeader.exthFlag and 0b100_0000 != 0) {
        buffer.position(mobiHeader.length + 16)
        readExth(buffer.slice())
    } else {
        emptyMap()
    }
    val kF8Header = if (mobiHeader.version >= 8) {
        readKF8Header(buffer)
    } else {
        null
    }
    return MobiEntryHeaders(palmDocHeader, mobiHeader, exth, kF8Header)
}

private fun readExth(buffer: ByteBuffer): Map<String, Any> {
    val magic = buffer.readString(0, 4)
    check(magic == "EXTH") { "Invalid EXTH header" }
    val count = buffer.readUInt32(8)
    var offset = 12
    val map = HashMap<String, Any>()
    for (i in 0..<count) {
        val type = buffer.readUInt32(offset)
        val start = (offset + 8)
        val length = (buffer.readUInt32(offset + 4) - 8)
        if (type in MobiReader.exthRecordTypeMap) {
            val exthRecordType = MobiReader.exthRecordTypeMap[type]!!
            val name = exthRecordType.name
            val data: Any = if (exthRecordType.type == "uint") {
                buffer.readUInt32(start)
            } else {
                buffer.readString(start, length)
            }
            if (exthRecordType.many) {
                if (!map.contains(name)) {
                    map[name] = arrayListOf<String>()
                }
                @Suppress("UNCHECKED_CAST")
                val array = map[name] as ArrayList<String>
                array.add(data as String)
            } else {
                map[name] = data
            }
        }
        offset = start + length
    }
    return map
}

private fun readPalmDocHeader(content: ByteBuffer): PalmDocHeader {

    val compression = content.readUInt16(0)
    val numTextRecords = content.readUInt16(8)
    val recordSize = content.readUInt16(10)
    val encryption = content.readUInt16(12)

    return PalmDocHeader(compression, numTextRecords, recordSize, encryption)
}

private fun readMobiHeader(content: ByteBuffer): MobiHeader {

    val identifier = content.readString(16, 4)

    check(identifier == "MOBI") { "Missing MOBI header" }

    val length = content.readUInt32(20)
    val type = content.readUInt32(24)
    val encoding = content.readUInt32(28)
    val uid = content.readUInt32(32)
    val version = content.readUInt32(36)
    val titleOffset = content.readUInt32(84)
    val titleLength = content.readUInt32(88)
    val localeRegion = content.readUInt8(94)
    val localeLanguage = content.readUInt8(95)
    val resourceStar = content.readUInt32(108)
    val huffcdic = content.readUInt32(112)
    val numHuffcdic = content.readUInt32(116)
    val exthFlag = content.readUInt32(128)
    val trailingFlags = content.readUInt32(240)
    val indx = content.readUInt32(244)
    val charset: Charset = when (encoding) {
        65001 -> Charsets.UTF_8
        1252 -> Charset.forName("windows-1252")
        else -> error("unknown charset $encoding")
    }
    val title = content.readString(titleOffset, titleLength, charset)

    val lang = MobiReader.mobiLangMap[localeLanguage]
    val language = lang?.getOrNull(localeRegion shr 2) ?: lang?.first() ?: ""

    return MobiHeader(
        identifier, length, type, encoding, uid, version, titleOffset, titleLength,
        localeRegion, localeLanguage, resourceStar, huffcdic, numHuffcdic, exthFlag,
        trailingFlags, indx, title, language
    )
}

private fun readKF8Header(content: ByteBuffer): KF8Header {
    val fdst = content.readUInt32(192)
    val numFdst = content.readUInt32(196)
    val frag = content.readUInt32(248)
    val skel = content.readUInt32(252)
    val guide = content.readUInt32(260)

    return KF8Header(fdst, numFdst, frag, skel, guide)
}
