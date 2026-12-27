package com.farfarfun.funread.lib.cronet

import okhttp3.RequestBody
import okio.Buffer
import okio.BufferedSource
import okio.Pipe
import okio.buffer
import org.chromium.net.UploadDataProvider
import org.chromium.net.apihelpers.UploadDataProviders
import org.chromium.net.UploadDataSink
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService

internal fun uploadProvider(body: RequestBody, executor: ExecutorService): UploadDataProvider {
    val size = body.contentLength()
    if (size in 0..BUFFER_SIZE.toLong() && !body.isOneShot()) {
        val buffer = Buffer()
        body.writeTo(buffer)
        if (buffer.size != size) throw IOException("Unexpected upload size")
        return UploadDataProviders.create(buffer.readByteArray())
    }
    return object : UploadDataProvider() {
        private var source: BufferedSource? = null
        private var remaining = size

        private fun stream(): BufferedSource {
            val pipe = Pipe(BUFFER_SIZE.toLong())
            executor.execute {
                try {
                    pipe.sink.buffer().use { body.writeTo(it) }
                } catch (_: Exception) {
                    pipe.cancel()
                }
            }
            return pipe.source.buffer().also { source = it }
        }

        override fun getLength() = size

        override fun read(sink: UploadDataSink, buffer: ByteBuffer) {
            require(buffer.hasRemaining())
            val count = (source ?: stream()).read(buffer)
            if (size >= 0) {
                if (count < 0 || count > remaining) throw IOException("Unexpected upload size")
                remaining -= count
            }
            sink.onReadSucceeded(count < 0)
        }

        override fun rewind(sink: UploadDataSink) {
            if (body.isOneShot()) throw IOException("Cannot replay a one-shot upload")
            source?.close()
            source = null
            remaining = size
            sink.onRewindSucceeded()
        }

        override fun close() {
            source?.close()
            super.close()
        }
    }
}
