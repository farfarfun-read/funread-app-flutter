package com.farfarfun.funread.api

import android.net.Uri
import cn.hutool.core.util.HexUtil
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.openInputStream
import kotlinx.coroutines.ensureActive
import splitties.init.appCtx
import java.io.File
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.coroutines.coroutineContext

// Capture the shared layout and the selected style together, before starting any file I/O.
internal class ReaderStyleExport {
    private val fileName = ReadBookConfig.config.name.ifBlank { "readConfig" } + ".zip"
    private val style = ReadBookConfig.getExportConfig()

    suspend fun write(directory: Uri): String {
        safeImportName(fileName)
        val staging = File(appCtx.cacheDir, "style-${UUID.randomUUID()}")
        check(staging.mkdir()) { "无法创建导出目录" }
        try {
            val archive = File(staging, fileName)
            ZipOutputStream(archive.outputStream().buffered()).use { zip ->
                val config = style.copy()
                if (config.textFont.isNotEmpty()) {
                    val font = FileDoc.fromFile(config.textFont)
                    font.openInputStream().getOrNull()?.use { input ->
                        safeImportName(font.name)
                        zip.putNextEntry(ZipEntry(font.name))
                        input.copyTo(zip)
                        zip.closeEntry()
                        config.textFont = font.name
                    }
                }
                zip.putNextEntry(ZipEntry(ReadBookConfig.configFileName))
                zip.write(GSON.toJson(config).toByteArray())
                zip.closeEntry()
                val backgrounds = mutableSetOf<File>()
                repeat(3) { index ->
                    coroutineContext.ensureActive()
                    val image = File(config.getBgPath(index) ?: return@repeat)
                    if (!image.isFile || !backgrounds.add(image)) return@repeat
                    safeImportName(image.name)
                    zip.putNextEntry(ZipEntry(image.name))
                    image.inputStream().use { it.copyTo(zip) }
                    zip.closeEntry()
                }
            }
            publishExports(directory.toString(), listOf(archive), coroutineContext) {}
            return fileName
        } finally {
            staging.deleteRecursively()
        }
    }
}

private inline fun <T> withStyleArchive(read: (File) -> T): T {
    val archive = File.createTempFile("style-", ".zip", appCtx.cacheDir)
    return try {
        read(archive)
    } finally {
        archive.delete()
    }
}

internal suspend fun importReaderStyle(url: String): Config = withStyleArchive { archive ->
    checkNotNull(downloadImport(url.trim(), layout = true, file = archive))
}

internal suspend fun importReaderStyle(uri: Uri): Config = withStyleArchive { archive ->
    uri.inputStream(appCtx).getOrThrow().use { input ->
        archive.outputStream().use { input.copyTo(it) }
    }
    coroutineContext.ensureActive()
    ReadBookConfig.import(archive)
}

internal suspend fun saveReaderBackground(uri: Uri): String {
    val source = FileDoc.fromUri(uri, false)
    val extension = source.name.substringAfterLast('.', "").takeIf {
        it.isNotEmpty() && it.all(Char::isLetterOrDigit)
    } ?: "jpg"
    val dir = File(appCtx.externalFiles, "bg")
    check(dir.mkdirs() || dir.isDirectory) { "无法创建背景目录" }
    val staged = File.createTempFile("background-", ".tmp", dir)
    try {
        // Providers can return a one-shot stream. Hash exactly the bytes being saved.
        val md5 = MessageDigest.getInstance("MD5")
        DigestInputStream(uri.inputStream(appCtx).getOrThrow(), md5).use { input ->
            staged.outputStream().use { input.copyTo(it) }
        }
        check(staged.length() > 0 && (source.size <= 0 || staged.length() == source.size)) { "背景图片不完整" }
        val name = "${HexUtil.encodeHexStr(md5.digest())}.$extension"
        coroutineContext.ensureActive()
        check(staged.renameTo(File(dir, name))) { "无法保存背景图片" }
        return name
    } finally {
        staged.delete()
    }
}
