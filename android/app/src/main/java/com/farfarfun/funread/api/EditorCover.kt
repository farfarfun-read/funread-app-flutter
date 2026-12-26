package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.openInputStream
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStream

internal class EditorCover {
    var loading = false
        private set

    fun select(scope: CoroutineScope, uri: Uri, progress: (Boolean) -> Unit, done: (Result<String>) -> Unit) {
        if (loading) return
        scope.launch {
            loading = true
            try {
                progress(true)
                val result = runCatching { importEditorCover(uri) }
                ensureActive()
                done(result)
            } finally {
                loading = false
                if (isActive) progress(false)
            }
        }
    }
}

private suspend fun importEditorCover(uri: Uri): String = withContext(IO) {
    val source = when (uri.scheme) {
        "content" -> FileDoc.fromDocumentFile(checkNotNull(DocumentFile.fromSingleUri(appCtx, uri)) {
            "无法读取封面"
        })
        "file", null -> FileDoc.fromFile(File(requireNotNull(uri.path)))
        else -> error("请选择本地图片")
    }
    storeEditorCover(source, appCtx.externalFiles.resolve("covers")).absolutePath
}

// A picker may grant a single read of the URI. Hash and validate the staged bytes, never reopen it.
internal suspend fun storeEditorCover(
    source: FileDoc, directory: File, open: () -> InputStream = { source.openInputStream().getOrThrow() }
): File {
    require(!source.isDir) { "请选择图片文件" }
    check(directory.isDirectory || directory.mkdirs() || directory.isDirectory) { "无法创建封面目录" }
    val staged = File.createTempFile(".cover-", ".tmp", directory)
    val context = currentCoroutineContext()
    try {
        context.ensureActive()
        open().use { input ->
            staged.outputStream().buffered().use { output ->
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                while (true) {
                    context.ensureActive()
                    val count = input.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                }
            }
        }
        check(staged.length() > 0 && (source.size <= 0 || staged.length() == source.size)) {
            "封面读取不完整"
        }
        context.ensureActive()
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(staged.path, bounds)
        check(bounds.outWidth > 0 && bounds.outHeight > 0) { "无法识别封面图片" }
        bounds.inJustDecodeBounds = false
        bounds.inSampleSize = maxOf(bounds.outWidth, bounds.outHeight) / 128 + 1
        checkNotNull(BitmapFactory.decodeFile(staged.path, bounds)) { "无法读取封面图片" }.recycle()
        val suffix = source.name.substringAfterLast('.', "").takeIf {
            it.length in 1..12 && it.all(Char::isLetterOrDigit)
        } ?: "img"
        val digest = staged.inputStream().use { MD5Utils.md5Encode(it) }
        val target = directory.resolve("$digest.$suffix")
        context.ensureActive()
        check(staged.renameTo(target)) { "无法保存封面" }
        return target
    } finally {
        staged.delete()
    }
}
