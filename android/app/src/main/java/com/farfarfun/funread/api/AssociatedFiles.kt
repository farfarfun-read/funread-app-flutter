package com.farfarfun.funread.api

import android.net.Uri
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.InvalidBooksDirException
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.checkWrite
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.normalizeFileName
import com.farfarfun.funread.utils.openInputStream
import java.io.File
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

internal class AssociatedFile(val original: FileDoc, val file: FileDoc, val rules: String?) {
    val kind = fileKind(original.name)
    val needsFolder = original.isContentScheme || kind != FileKind.BOOK

    suspend fun open(storage: String?): Book {
        coroutineContext.ensureActive()
        if (storage == null || !needsFolder) {
            require(kind == FileKind.BOOK) { "请选择书籍保存位置" }
            return importSingleBook(original, coroutineContext)
        }
        if (!FileDoc.fromDir(storage).checkWrite()) throw InvalidBooksDirException("请重新设置书籍保存位置")
        if (kind == FileKind.ARCHIVE) {
            return importBookArchive(file, storage, context = coroutineContext).first()
        }
        original.shelfOwner()?.let { return it }
        val name = if (kind == FileKind.BOOK) file.name else "${file.name}.txt"
        return checkNotNull(storeBookStream(file.openInputStream().getOrThrow(), name, storage,
            importBook = true, context = coroutineContext).second)
    }
}

// Grants from another app can expire or allow only one read. Keep the bytes until the picker closes.
internal suspend fun associatedFile(uri: Uri, temp: File): AssociatedFile {
    val original = FileDoc.fromUri(uri, false)
    val name = original.name.normalizeFileName()
    require(name.isNotBlank() && name != "." && name != ".." && '\u0000' !in name) { "非法文件名" }
    val file = if (!uri.isContentScheme()) original else {
        check(temp.mkdir())
        val copy = File(temp, name)
        original.openInputStream().getOrThrow().use { input ->
            copy.outputStream().use { output ->
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                while (true) {
                    coroutineContext.ensureActive()
                    val count = input.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                }
            }
        }
        check(original.size <= 0 || original.size == copy.length()) { "文件读取不完整" }
        FileDoc.fromFile(copy)
    }
    val kind = if (fileKind(file.name) == FileKind.ARCHIVE) null else try {
        file.openInputStream().getOrThrow().use(::detectRules).ifBlank { null }
    } catch (_: com.google.gson.stream.MalformedJsonException) {
        null
    } catch (_: java.io.EOFException) {
        null
    }
    return AssociatedFile(original, file, kind)
}
