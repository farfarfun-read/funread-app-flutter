@file:Suppress("unused")

package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore
import java.io.InputStream
import java.io.File

fun File.getFile(vararg subDirFiles: String): File {
    val path = FileUtils.getPath(this, *subDirFiles)
    return File(path)
}

fun File.exists(vararg subDirFiles: String): Boolean {
    return getFile(*subDirFiles).exists()
}

@Throws(Exception::class)
fun File.listFileDocs(filter: FileDocFilter? = null): ArrayList<FileDoc> {
    val docList = arrayListOf<FileDoc>()
    listFiles()?.forEach {
        val item = FileDoc.fromFile(it)
        if (filter == null || filter.invoke(item)) {
            docList.add(item)
        }
    }
    return docList
}

fun File.createFileIfNotExist(): File {
    if (!exists()) {
        parentFile?.createFolderIfNotExist()
        createNewFile()
    }
    return this
}

internal fun File.recoverFile() = NativeCore.recoverFile(absolutePath.toCharArray())

internal fun File.readSnapshot() = if (recoverFile()) readText() else null

internal fun File.writeSnapshot(bytes: ByteArray?) = NativeCore.writeSnapshot(absolutePath.toCharArray(), bytes)

internal fun File.publish(input: InputStream, check: Runnable? = null) {
    NativeCore.publishFile(absolutePath.toCharArray(), input, check)
}

fun File.createFolderIfNotExist(): File {
    if (!exists()) {
        mkdirs()
    }
    return this
}

fun File.createFolderReplace(): File {
    if (exists()) {
        FileUtils.delete(this, true)
    }
    mkdirs()
    return this
}

fun File.checkWrite(): Boolean = NativeCore.checkWrite(absolutePath.toCharArray())
