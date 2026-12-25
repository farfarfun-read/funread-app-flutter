package com.farfarfun.funread.lib.mobi

import android.os.ParcelFileDescriptor
import com.farfarfun.funread.lib.mobi.utils.readString
import com.farfarfun.funread.lib.mobi.utils.readUInt16
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel

class PDBFile(private val pfd: ParcelFileDescriptor) {
    private val fc: FileChannel = FileInputStream(pfd.fileDescriptor).channel
    private val offsets: IntArray
    val name: String
    val type: String
    val creator: String
    val recordCount: Int

    init {
        var buffer = ByteBuffer.allocate(79)
        readFully(buffer, 0)
        name = buffer.readString(0, 32)
        type = buffer.readString(60, 4)
        creator = buffer.readString(64, 4)
        recordCount = buffer.readUInt16(76)

        buffer = ByteBuffer.allocate(recordCount * 8)
        readFully(buffer, 78)
        offsets = pdbOffsets(buffer)
    }

    private fun readFully(buffer: ByteBuffer, start: Long) {
        while (buffer.hasRemaining()) {
            check(fc.read(buffer, start + buffer.position()) > 0) { "Truncated PDB record" }
        }
    }

    fun getRecordData(index: Int): ByteBuffer {
        if (index < 0 || index >= recordCount) {
            throw IndexOutOfBoundsException("Record index out of bounds")
        }
        val start = offsets[index].toLong()
        val size = fc.size()
        val end = offsets.getOrNull(index + 1)?.toLong() ?: size
        require(start >= 0 && end in start..size && end - start <= Int.MAX_VALUE) { "Invalid PDB record bounds" }
        val buffer = ByteBuffer.allocate((end - start).toInt())
        readFully(buffer, start)
        return buffer
    }

    fun close() {
        fc.close()
        pfd.close()
    }

}
