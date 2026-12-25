package com.farfarfun.funread.lib.mobi

import com.farfarfun.funread.lib.mobi.decompress.Decompressor
import com.farfarfun.funread.lib.mobi.decompress.HuffcdicDecompressor
import com.farfarfun.funread.lib.mobi.decompress.Lz77Decompressor
import com.farfarfun.funread.lib.mobi.decompress.PlainDecompressor
import com.farfarfun.funread.lib.mobi.entities.IndexData
import com.farfarfun.funread.lib.mobi.entities.MobiEntryHeaders
import com.farfarfun.funread.lib.mobi.entities.MobiMetadata
import com.farfarfun.funread.lib.mobi.entities.NCX
import com.farfarfun.funread.lib.mobi.entities.TOC
import java.io.ByteArrayInputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.charset.Charset
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

@Suppress("SpellCheckingInspection")
abstract class MobiBook(
    private val pdbFile: PDBFile,
    val headers: MobiEntryHeaders,
    private val kf8BoundaryOffset: Int,
    private val resourceStart: Int,
) {
    val mobi = headers.mobi
    val palmdoc = headers.palmdoc
    private val exth = headers.exth
    private val trailingFlags = mobi.trailingFlags

    val charset: Charset = when (val charset = mobi.encoding) {
        65001 -> Charsets.UTF_8
        1252 -> Charset.forName("windows-1252")
        else -> error("unknown charset $charset")
    }

    private val decompressor: Decompressor = when (val compression = palmdoc.compression) {
        1 -> PlainDecompressor()
        2 -> Lz77Decompressor(max(4096, palmdoc.recordSize))
        17480 -> HuffcdicDecompressor(this, mobi)
        else -> error("unknown compression $charset")
    }

    @Suppress("UNCHECKED_CAST")
    val metadata: MobiMetadata by lazy {
        MobiMetadata(
            mobi.uid.toString(),
            exth["title"] as? String ?: mobi.title,
            exth["creator"] as? List<String> ?: emptyList(),
            exth["publisher"] as? String ?: "",
            exth["language"] as? String ?: mobi.languege,
            exth["date"] as? String ?: "",
            exth["description"] as? String ?: "",
            exth["subject"] as? List<String> ?: emptyList(),
            exth["rights"] as? String ?: ""
        )
    }

    var toc: List<TOC>? = null

    private var textRecordOffsets = arrayListOf<Int>()

    init {
        buildTextRecordOffsets()
    }

    private fun buildTextRecordOffsets() {
        var offset = 0
        for (i in 0..<palmdoc.numTextRecords) {
            val length = getTextRecord(i).size
            require(length <= Int.MAX_VALUE - offset) { "MOBI text exceeds addressable size" }
            offset += length
            textRecordOffsets.add(offset)
        }
    }

    fun getRecord(index: Int): ByteBuffer {
        return pdbFile.getRecordData(kf8BoundaryOffset + index)
    }

    fun getTextRecord(index: Int): ByteArray {
        if (index !in 0 until palmdoc.numTextRecords) {
            throw IndexOutOfBoundsException("Text record index out of bounds")
        }
        var content = getRecord(index + 1).array()
        content = removeTrailingEntries(content, trailingFlags)
        return decompressor.decompress(content)
    }

    protected fun readTextBytes(offset: Int, length: Int): ByteArray {
        val input = getTextRecordInputStream()
        require(offset in 0..input.available() && length in 0..(input.available() - offset)) {
            "Invalid MOBI section bounds"
        }
        if (length == 0) return byteArrayOf()
        check(input.skip(offset.toLong()) == offset.toLong())
        return ByteArray(length).also { check(input.read(it) == length) { "Truncated MOBI section" } }
    }

    fun getTextRecordInputStream(): InputStream {
        return object : InputStream() {

            private var index = -1
            private var bis: ByteArrayInputStream = emptyByteArrayInputStream
            private var available = textRecordOffsets.lastOrNull() ?: 0
            private var pos = 0

            override fun read(): Int {
                if (index >= palmdoc.numTextRecords) {
                    return -1
                }

                while (bis.available() == 0) {
                    if (++index >= palmdoc.numTextRecords) {
                        return -1
                    }
                    bis = getTextRecord(index).inputStream()
                }

                val b = bis.read()

                available--
                pos++

                return b
            }

            override fun skip(n: Long): Long {
                if (n <= 0L || available == 0) return 0L
                val n1 = min(available.toLong(), n).toInt()
                if (n1 == available) {
                    index = palmdoc.numTextRecords
                    available = 0
                    return n1.toLong()
                }

                if (n1 < bis.available()) {
                    bis.skip(n1.toLong())

                    available -= n1
                    pos += n1

                    return n1.toLong()
                }

                val bIndex = textRecordOffsets.binarySearch(pos + n1)
                index = abs(bIndex + 1)

                bis = getTextRecord(index).inputStream()

                val offset = textRecordOffsets.getOrNull(index - 1) ?: 0
                bis.skip((pos + n1 - offset).toLong())

                available -= n1
                pos += n1

                return n1.toLong()
            }

            override fun available(): Int {
                return available
            }

        }
    }

    fun getResource(index: Int): ByteBuffer {
        return pdbFile.getRecordData(resourceStart + index)
    }

    fun getNCX(): List<NCX>? {
        val indxIndex = mobi.indx
        if (indxIndex == -1) {
            return null
        }
        val indexData = getIndexData(indxIndex)
        val items = indexData.table.mapIndexed { index, indexEntry ->
            val tagMap = indexEntry.tagMap
            NCX(
                index,
                tagMap[1]?.tagValues?.getOrNull(0),
                tagMap[2]?.tagValues?.getOrNull(0),
                indexData.cncx[tagMap[3].tagValues[0]],
                tagMap[4]?.tagValues?.getOrNull(0),
                tagMap[6]?.tagValues,
                tagMap[21]?.tagValues?.getOrNull(0),
                tagMap[22]?.tagValues?.getOrNull(0),
                tagMap[23]?.tagValues?.getOrNull(0),
            )
        }

        val parentItemMap = hashMapOf<Int, ArrayList<NCX>>()

        items.forEach {
            val parent = it.parent ?: return@forEach
            val array = parentItemMap.getOrPut(parent) { arrayListOf() }
            array.add(it)
        }

        fun getChildren(item: NCX): NCX {
            if (item.firstChild == null) return item
            item.children = parentItemMap[item.index]?.map(::getChildren)
            return item
        }

        return items.filter { it.headingLevel == 0 }.map(::getChildren)
    }

    fun getCover(): ByteArray? {
        val coverOffset = exth["coverOffset"] as? Int
        val thumbnailOffset = exth["thumbnailOffset"] as? Int

        if (coverOffset != null && coverOffset != -1) {
            return getResource(coverOffset).array()
        }

        if (thumbnailOffset != null && thumbnailOffset != -1) {
            return getResource(thumbnailOffset).array()
        }

        return null
    }

    fun getIndexData(indxIndex: Int): IndexData = parseIndex(indxIndex)

    fun close() {
        pdbFile.close()
    }

    protected fun finalize() {
        close()
    }

    companion object {
        private val emptyByteArrayInputStream = ByteArrayInputStream(ByteArray(0))
    }

}
