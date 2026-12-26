package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import android.app.DownloadManager
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import androidx.core.net.toUri
import com.farfarfun.funread.exception.NoStackTraceException
import java.io.File
import java.io.InputStream
import java.io.OutputStream


data class FileDoc(
    val name: String,
    val isDir: Boolean,
    val size: Long,
    val lastModified: Long,
    val uri: Uri
) {

    override fun toString(): String {
        return if (uri.isContentScheme()) uri.toString() else uri.path!!
    }

    val isContentScheme get() = uri.isContentScheme()

    fun readBytes(): ByteArray {
        return uri.readBytes(appCtx)
    }

    fun readText(): String {
        return uri.readText(appCtx)
    }

    fun asFile(): File? = if (isContentScheme) null else File(checkNotNull(uri.path))

    companion object {
        fun fromDir(path: String): FileDoc {
            return if (path.startsWith('/')) fromFile(File(path)) else fromUri(path.toUri(), true)
        }

        fun fromFile(path: String): FileDoc {
            return if (path.startsWith('/')) fromFile(File(path)) else fromUri(path.toUri(), false)
        }

        fun fromDir(uri: Uri): FileDoc {
            return fromUri(uri, true)
        }

        fun fromUri(uri: Uri, isDir: Boolean): FileDoc {
            if (!uri.isContentScheme()) {
                val file = File(checkNotNull(uri.path))
                return FileDoc(file.name, isDir, file.length(), file.lastModified(), uri)
            }
            val target = when {
                isDir && !DocumentsContract.isDocumentUri(appCtx, uri) ->
                    DocumentsContract.buildDocumentUriUsingTree(uri, DocumentsContract.getTreeDocumentId(uri))
                !isDir && uri.host == "downloads" -> {
                    val query = DownloadManager.Query().setFilterById(checkNotNull(uri.lastPathSegment).toLong())
                    appCtx.requireSystemService<DownloadManager>().query(query)?.use {
                        if (it.moveToFirst()) it.getString(it.getColumnIndexOrThrow(DownloadManager.COLUMN_LOCAL_URI))
                            ?.let(Uri::parse) else null
                    } ?: uri
                }
                else -> uri
            }
            if (!target.isContentScheme()) return fromUri(target, isDir)
            return document(target) ?: FileDoc("", isDir, 0L, 0L, target)
        }

        fun fromFile(file: File): FileDoc {
            return FileDoc(
                name = file.name,
                isDir = file.isDirectory,
                size = file.length(),
                lastModified = file.lastModified(),
                uri = Uri.fromFile(file)
            )
        }

    }
}

/**
 * 过滤器
 */
typealias FileDocFilter = (file: FileDoc) -> Boolean

private fun Cursor.text(column: String): String? = getColumnIndex(column).takeIf { it >= 0 }?.let(::getString)
private fun Cursor.number(column: String): Long = getColumnIndex(column).takeIf { it >= 0 }?.let(::getLong) ?: 0L

private fun Cursor.entry(uri: Uri) = FileDoc(
    text(Document.COLUMN_DISPLAY_NAME).orEmpty(),
    text(Document.COLUMN_MIME_TYPE) == Document.MIME_TYPE_DIR,
    number(Document.COLUMN_SIZE),
    number(Document.COLUMN_LAST_MODIFIED),
    uri
)

// Single-file pickers may only provide the two OpenableColumns.
private fun document(uri: Uri): FileDoc? =
    appCtx.contentResolver.query(uri, null, null, null, null)?.use {
        if (it.moveToFirst()) it.entry(uri) else null
    }

private val projection = arrayOf(
    Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_LAST_MODIFIED,
    Document.COLUMN_SIZE, Document.COLUMN_MIME_TYPE
)

fun FileDoc.list(filter: FileDocFilter? = null): ArrayList<FileDoc>? {
    if (!isDir) return null
    asFile()?.let { return it.listFileDocs(filter) }
    val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, DocumentsContract.getDocumentId(uri))
    val result = arrayListOf<FileDoc>()
    appCtx.contentResolver.query(children, projection, null, null, Document.COLUMN_DISPLAY_NAME)?.use { rows ->
        val id = rows.getColumnIndexOrThrow(Document.COLUMN_DOCUMENT_ID)
        while (rows.moveToNext()) {
            val child = rows.entry(DocumentsContract.buildDocumentUriUsingTree(uri, rows.getString(id)))
            if (filter == null || filter(child)) result.add(child)
        }
    } ?: throw NoStackTraceException("无法访问目录 $name")
    return result
}

fun FileDoc.find(name: String): FileDoc? = list { it.name == name }?.firstOrNull()

internal fun FileDoc.createDocument(name: String, mime: String): Uri {
    check(isContentScheme && isDir)
    return DocumentsContract.createDocument(appCtx.contentResolver, uri, mime, name)
        ?: throw SecurityException("无法创建文件 $name")
}

private fun FileDoc.child(name: String, directory: Boolean): FileDoc {
    com.farfarfun.funread.api.safeImportName(name)
    val matches = checkNotNull(list { it.name == name })
    check(matches.size <= 1) { "文件夹中有多个同名文件" }
    val child = matches.singleOrNull() ?: run {
        val path = createDocument(name, if (directory) Document.MIME_TYPE_DIR else FileUtils.getMimeType(name))
        checkNotNull(document(path)) { "无法读取新建的文件 $name" }
    }
    check(child.isDir == directory) { "名称已被占用 $name" }
    return child
}

fun FileDoc.createFileIfNotExist(fileName: String, vararg subDirs: String): FileDoc {
    if (isContentScheme) return createFolderIfNotExist(*subDirs).child(fileName, false)
    com.farfarfun.funread.api.safeImportName(fileName)
    val path = FileUtils.getPath(uri.path!!, *subDirs) + File.separator + fileName
    return FileDoc.fromFile(FileUtils.createFileIfNotExist(path))
}

fun FileDoc.createFolderIfNotExist(vararg subDirs: String): FileDoc {
    if (isContentScheme) return subDirs.fold(this) { parent, name -> parent.child(name, true) }
    return FileDoc.fromFile(FileUtils.createFolderIfNotExist(FileUtils.getPath(uri.path!!, *subDirs)))
}

fun FileDoc.openInputStream(): Result<InputStream> {
    return uri.inputStream(appCtx)
}

fun FileDoc.openOutputStream(): Result<OutputStream> {
    return uri.outputStream(appCtx)
}

fun FileDoc.openReadPfd(): Result<ParcelFileDescriptor> {
    return uri.toReadPfd(appCtx)
}

fun FileDoc.exists(): Boolean = asFile()?.exists() ?: (document(uri) != null)

fun FileDoc.writeText(text: String) {
    if (uri.isContentScheme()) {
        uri.writeText(appCtx, text)
    } else {
        File(uri.path!!).writeText(text)
    }
}

internal fun Uri.deleteDocument(): Boolean = DocumentsContract.deleteDocument(appCtx.contentResolver, this)

fun FileDoc.delete() {
    asFile()?.let { FileUtils.delete(it, true) } ?: uri.deleteDocument()
}

fun FileDoc.checkWrite(): Boolean {
    if (!isDir) throw NoStackTraceException("只能检查目录")
    asFile()?.let { return it.checkWrite() }
    return try {
        val name = java.util.UUID.randomUUID().toString()
        val test = createDocument(name, "text/plain")
        try {
            test.writeText(appCtx, name) && test.readText(appCtx) == name
        } finally {
            test.deleteDocument()
        }
    } catch (_: Exception) {
        false
    }
}
