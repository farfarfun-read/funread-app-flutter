package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import android.webkit.MimeTypeMap
import java.io.File
import java.io.IOException

object FileUtils {

    fun createFileIfNotExist(root: File, vararg subDirFiles: String): File {
        val filePath = getPath(root, *subDirFiles)
        return createFileIfNotExist(filePath)
    }

    fun createFolderIfNotExist(root: File, vararg subDirs: String): File {
        val filePath = getPath(root, *subDirs)
        return createFolderIfNotExist(filePath)
    }

    fun createFolderIfNotExist(filePath: String): File {
        val file = File(filePath)
        //如果文件夹不存在，就创建它
        if (!file.exists()) {
            file.mkdirs()
        }
        return file
    }

    @Synchronized
    fun createFileIfNotExist(filePath: String): File {
        val file = File(filePath)
        try {
            if (!file.exists()) {
                //创建父类文件夹
                file.parent?.let {
                    createFolderIfNotExist(it)
                }
                //创建文件
                file.createNewFile()
            }
        } catch (e: IOException) {
            e.printOnDebug()
        }
        return file
    }

    fun createFileWithReplace(filePath: String): File {
        val file = File(filePath)
        if (!file.exists()) {
            //创建父类文件夹
            file.parent?.let {
                createFolderIfNotExist(it)
            }
            //创建文件
            file.createNewFile()
        } else {
            file.delete()
            file.createNewFile()
        }
        return file
    }

    fun getPath(rootPath: String, vararg subDirFiles: String): String {
        val path = StringBuilder(rootPath)
        subDirFiles.forEach {
            if (it.isNotEmpty()) {
                if (!path.endsWith(File.separator)) {
                    path.append(File.separator)
                }
                path.append(it)
            }
        }
        return path.toString()
    }

    fun getPath(root: File, vararg subDirFiles: String): String {
        val path = StringBuilder(root.absolutePath)
        subDirFiles.forEach {
            if (it.isNotEmpty()) {
                path.append(File.separator).append(it)
            }
        }
        return path.toString()
    }

    fun getCachePath(): String {
        return appCtx.externalCache.absolutePath
    }

    fun exist(path: String): Boolean {
        val file = File(path)
        return file.exists()
    }

    fun delete(file: File, deleteRootDir: Boolean = false): Boolean {
        val mode = try {
            android.system.Os.lstat(file.path).st_mode
        } catch (_: android.system.ErrnoException) {
            return false
        }
        if (!android.system.OsConstants.S_ISDIR(mode)) return deleteEntry(file)
        val children = file.listFiles() ?: return false
        var removed = true
        for (child in children) if (!delete(child, true)) removed = false
        return if (deleteRootDir) removed && deleteEntry(file) else removed && children.isNotEmpty()
    }

    private fun deleteEntry(file: File): Boolean {
        if (file.delete()) return true
        // A filesystem may reject unlinking a busy name but allow renaming it first.
        val pending = File(file.parentFile, ".deleting-${java.util.UUID.randomUUID()}")
        return file.renameTo(pending) && pending.delete()
    }

    fun delete(path: String, deleteRootDir: Boolean = true) = delete(File(path), deleteRootDir)
    fun move(src: String, tar: String) = File(src).renameTo(File(tar))
    fun getName(path: String) = path.substringAfterLast(File.separator)
    fun getNameExcludeExtension(path: String) = File(path).nameWithoutExtension
    fun getExtension(pathOrUrl: String) = pathOrUrl.substringAfterLast('.', "ext")

    fun getMimeType(pathOrUrl: String) =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(getExtension(pathOrUrl)) ?: "*/*"
}
