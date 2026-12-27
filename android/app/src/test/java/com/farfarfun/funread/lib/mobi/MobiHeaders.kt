package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.entities.ExthRecordType
import com.farfarfun.funread.lib.mobi.entities.KF8Header
import com.farfarfun.funread.lib.mobi.entities.MobiEntryHeaders
import com.farfarfun.funread.lib.mobi.entities.MobiHeader
import com.farfarfun.funread.lib.mobi.entities.PalmDocHeader
import com.farfarfun.funread.lib.mobi.utils.readString
import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.lib.mobi.utils.readUInt32
import java.nio.ByteBuffer
import java.nio.charset.Charset

internal fun MobiReader.readMobiEntryHeaders(buffer: ByteBuffer): MobiEntryHeaders {
    val bytes = if (buffer.hasArray() && buffer.arrayOffset() == 0 && buffer.limit() == buffer.array().size) {
        buffer.array()
    } else {
        ByteArray(buffer.limit()).also { buffer.duplicate().apply { position(0) }.get(it) }
    }
    val fields = requireNotNull(RowReference.mobiHeader(bytes)) { "Invalid MOBI header" }
    val palmdoc = PalmDocHeader(fields[0], fields[1], fields[2], fields[3])
    val mobi = readMobiHeader(buffer, fields)
    val exth = if (mobi.exthFlag and 64 != 0) {
        val start = mobi.length + 16
        require(start in 16..bytes.size) { "Invalid EXTH position" }
        val records = requireNotNull(RowReference.mobiExth(bytes, start)) { "Invalid EXTH header" }
        buffer.position(start)
        readExth(buffer.slice(), records)
    } else emptyMap()
    val kf8 = if (mobi.version >= 8) {
        KF8Header(fields[19], fields[20], fields[21], fields[22], fields[23])
    } else null
    return MobiEntryHeaders(palmdoc, mobi, exth, kf8)
}

private fun readExth(buffer: ByteBuffer, fields: IntArray): Map<String, Any> {
    val map = HashMap<String, Any>()
    for (i in fields.indices step 3) {
        val type = fields[i]
        val start = fields[i + 1]
        val length = fields[i + 2]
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
    }
    return map
}

private fun readMobiHeader(content: ByteBuffer, fields: IntArray): MobiHeader {

    val identifier = "MOBI"

    val length = fields[4]
    val type = fields[5]
    val encoding = fields[6]
    val uid = fields[7]
    val version = fields[8]
    val titleOffset = fields[9]
    val titleLength = fields[10]
    val localeRegion = fields[11]
    val localeLanguage = fields[12]
    val resourceStar = fields[13]
    val huffcdic = fields[14]
    val numHuffcdic = fields[15]
    val exthFlag = fields[16]
    val trailingFlags = fields[17]
    val indx = fields[18]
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
