package com.farfarfun.funread.service

import java.io.File
import java.io.IOException
import java.io.InputStream

// Players and prefetchers share this directory. Publish only complete responses.
internal fun File.saveSpeech(input: InputStream) {
    input.use { source ->
        val folder = requireNotNull(parentFile)
        if (!folder.isDirectory && !folder.mkdirs() && !folder.isDirectory) {
            throw IOException("Cannot create speech cache")
        }
        val pending = File.createTempFile("speech-", ".tmp", folder)
        try {
            val size = pending.outputStream().use { source.copyTo(it) }
            if (size == 0L || !pending.renameTo(this)) throw IOException("Cannot save speech audio")
        } finally {
            pending.delete()
        }
    }
}
