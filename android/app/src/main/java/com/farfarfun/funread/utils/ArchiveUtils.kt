package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.model.NativeCore
import java.io.File

internal object ArchiveUtils {
    private const val TEMP_FOLDER_NAME = "ArchiveTemp"
    val TEMP_PATH get() = File(appCtx.externalCache, TEMP_FOLDER_NAME).absolutePath

    fun isArchive(name: String) = fileKind(name) == FileKind.ARCHIVE

    private fun scan(source: FileDoc, root: File?, check: Runnable?, accept: (String) -> Boolean) {
        require(!source.isDir && isArchive(source.name)) { "请选择 7z、RAR 或 ZIP 文件" }
        source.openReadPfd().getOrThrow().use {
            NativeCore.scanArchive(it.fd, root?.absolutePath, { name -> accept(name) }, check)
        }
    }

    fun getArchiveFilesName(source: FileDoc, filter: (String) -> Boolean): List<String> {
        val names = mutableListOf<String>()
        scan(source, null, null) { filter(it) && names.add(it) }
        return names
    }

    fun deCompress(
        source: FileDoc, temp: File, check: Runnable? = null, filter: (String) -> Boolean
    ): List<File> {
        val root = File(temp, MD5Utils.md5Encode16(source.name))
        val files = mutableListOf<File>()
        scan(source, root, check) { filter(it) && files.add(File(root, it)) }
        return files
    }

    fun unpackScript(file: File, check: Runnable): String {
        val key = MD5Utils.md5Encode16(file.name)
        scan(FileDoc.fromFile(file), File(File(TEMP_PATH).createFolderIfNotExist(), key), check) { true }
        return "$TEMP_FOLDER_NAME/$key"
    }
}
