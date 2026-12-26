package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.BitmapUtils
import android.net.Uri
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.openInputStream
import com.farfarfun.funread.utils.publish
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
                val result = runCatching { importImage(uri, "covers").absolutePath }
                ensureActive()
                done(result)
            } finally {
                loading = false
                if (isActive) progress(false)
            }
        }
    }
}

internal suspend fun importImage(uri: Uri, folder: String): File = withContext(IO) {
    val source = when (uri.scheme) {
        "content" -> FileDoc.fromUri(uri, false)
        "file", null -> FileDoc.fromFile(File(requireNotNull(uri.path)))
        else -> error("请选择本地图片")
    }
    safeImportName(folder)
    storeEditorCover(source, appCtx.externalFiles.resolve(folder))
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
        open().use { staged.publish(it) { context.ensureActive() } }
        check(staged.length() > 0 && (source.size <= 0 || staged.length() == source.size)) {
            "封面读取不完整"
        }
        context.ensureActive()
        checkNotNull(BitmapUtils.decodeBitmap(staged.path, 128, 128)) { "无法识别图片" }.recycle()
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
