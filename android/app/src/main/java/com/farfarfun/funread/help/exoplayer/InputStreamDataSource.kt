package com.farfarfun.funread.help.exoplayer

import android.annotation.SuppressLint
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSpec
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import kotlin.math.min


@SuppressLint("UnsafeOptInUsageError")
class InputStreamDataSource(private val supplier: () -> InputStream) : BaseDataSource(false) {
    private var dataSpec: DataSpec? = null
    private var bytesRemaining: Long = 0
    private var inputStream: InputStream? = null

    @Throws(IOException::class)
    override fun open(dataSpec: DataSpec): Long {
        check(inputStream == null)
        transferInitializing(dataSpec)
        val stream = supplier()
        try {
            // A resumed request may need several skips, including streams that never support skip().
            var position = dataSpec.position
            while (position > 0) {
                val skipped = stream.skip(position)
                if (skipped > 0) position -= skipped
                else if (stream.read() == -1) throw EOFException()
                else position--
            }
        } catch (e: Exception) {
            stream.close()
            throw e
        }
        this.dataSpec = dataSpec
        inputStream = stream
        bytesRemaining = dataSpec.length
        transferStarted(dataSpec)
        return bytesRemaining
    }

    override fun getUri(): Uri? = dataSpec?.uri

    @Throws(IOException::class)
    override fun read(buffer: ByteArray, offset: Int, readLength: Int): Int {
        if (readLength == 0) {
            return 0
        } else if (bytesRemaining == 0L) {
            return C.RESULT_END_OF_INPUT
        }

        val bytesToRead =
            if (bytesRemaining == C.LENGTH_UNSET.toLong()) readLength
            else min(bytesRemaining, readLength.toLong()).toInt()

        val bytesRead = checkNotNull(inputStream).read(buffer, offset, bytesToRead)

        if (bytesRead == -1) {
            if (bytesRemaining != C.LENGTH_UNSET.toLong()) {
                // End of stream reached having not read sufficient data.
                throw EOFException()
            }
            return C.RESULT_END_OF_INPUT
        }

        if (bytesRemaining != C.LENGTH_UNSET.toLong()) {
            bytesRemaining -= bytesRead.toLong()
        }
        bytesTransferred(bytesRead)

        return bytesRead
    }

    @Throws(IOException::class)
    override fun close() {
        val stream = inputStream ?: return
        inputStream = null
        dataSpec = null
        try {
            stream.close()
        } finally {
            transferEnded()
        }
    }
}
