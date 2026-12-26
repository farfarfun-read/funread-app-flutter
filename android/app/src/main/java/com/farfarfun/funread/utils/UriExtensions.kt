package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.fragment.app.Fragment
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import okhttp3.MediaType
import okhttp3.RequestBody
import okio.BufferedSink
import okio.source
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.nio.charset.Charset

fun Uri.isContentScheme() = this.scheme == "content"

fun Uri.isFileScheme() = this.scheme == "file"

/**
 * 读取URI
 */
fun Fragment.readUri(uri: Uri?, success: (fileDoc: FileDoc, inputStream: InputStream) -> Unit) {
    uri ?: return
    try {
        if (uri.isContentScheme()) {
            val fileDoc = FileDoc.fromUri(uri, false)
            requireContext().contentResolver.openInputStream(uri)!!.use { inputStream ->
                success.invoke(fileDoc, inputStream)
            }
        } else {
            PermissionsCompat.Builder()
                .addPermissions(*Permissions.Group.STORAGE)
                .rationale(R.string.get_storage_per)
                .onGranted {
                    RealPathUtil.getPath(requireContext(), uri)?.let { path ->
                        val file = File(path)
                        val fileDoc = FileDoc.fromFile(file)
                        FileInputStream(file).use { inputStream ->
                            success.invoke(fileDoc, inputStream)
                        }
                    }
                }
                .request()
        }
    } catch (e: Exception) {
        e.printOnDebug()
        AppLog.put("读取Uri出错\n$uri\n$e", e, true)
    }
}

@Throws(Exception::class)
fun Uri.readBytes(context: Context): ByteArray = inputStream(context).getOrThrow().use { it.readBytes() }

fun Uri.readText(context: Context): String = String(readBytes(context))

@Throws(Exception::class)
fun Uri.writeBytes(
    context: Context,
    byteArray: ByteArray
): Boolean {
    if (this.isContentScheme()) {
        context.contentResolver.openOutputStream(this, "wt")?.use { it.write(byteArray) } ?: return false
        return true
    } else {
        val path = RealPathUtil.getPath(context, this)
        if (path?.isNotEmpty() == true) {
            File(path).writeBytes(byteArray)
            return true
        }
    }
    return false
}

@Throws(Exception::class)
fun Uri.writeText(context: Context, text: String, charset: Charset = Charsets.UTF_8): Boolean {
    return writeBytes(context, text.toByteArray(charset))
}

fun Uri.writeBytes(
    context: Context,
    fileName: String,
    byteArray: ByteArray
): Boolean {
    if (this.isContentScheme()) {
        return FileDoc.fromDir(this).createFileIfNotExist(fileName).uri.writeBytes(context, byteArray)
    } else {
        FileUtils.createFileWithReplace(path + File.separatorChar + fileName)
            .writeBytes(byteArray)
        return true
    }
}

private fun Uri.localFile(context: Context): File {
    val file = RealPathUtil.getPath(context, this)?.takeIf { it.isNotEmpty() }?.let(::File)
        ?: throw NoStackTraceException("未获取到文件")
    if (!file.exists()) throw NoStackTraceException("文件不存在")
    return file
}

private inline fun <T : Any> Uri.open(block: () -> T?): Result<T> = runCatching {
    block() ?: throw NoStackTraceException("打开文件失败\n$this")
}.onFailure {
    it.printOnDebug()
    AppLog.put("打开文件失败：${it.localizedMessage}", it)
}

fun Uri.inputStream(context: Context): Result<InputStream> = open {
    if (isContentScheme()) context.contentResolver.openInputStream(this)
    else FileInputStream(localFile(context))
}

fun Uri.outputStream(context: Context): Result<OutputStream> = open {
    if (isContentScheme()) context.contentResolver.openOutputStream(this, "wt")
    else FileOutputStream(localFile(context))
}

fun Uri.toReadPfd(context: Context): Result<ParcelFileDescriptor> = open {
    if (isContentScheme()) context.contentResolver.openFileDescriptor(this, "r")
    else ParcelFileDescriptor.open(localFile(context), ParcelFileDescriptor.MODE_READ_ONLY)
}

fun Uri.toRequestBody(contentType: MediaType? = null): RequestBody {
    val uri = this
    return object : RequestBody() {
        override fun contentType() = contentType

        override fun contentLength(): Long {
            if (!uri.isContentScheme()) return uri.localFile(appCtx).length()
            return appCtx.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.SIZE),
                null, null, null)?.use {
                val size = it.getColumnIndex(android.provider.OpenableColumns.SIZE)
                if (size >= 0 && it.moveToFirst() && !it.isNull(size)) it.getLong(size) else -1L
            } ?: -1L
        }

        override fun writeTo(sink: BufferedSink) {
            uri.inputStream(appCtx).getOrThrow().source().use { source ->
                sink.writeAll(source)
            }
        }
    }
}

fun Uri.canRead(): Boolean {
    return appCtx.checkSelfUriPermission(
        this,
        Intent.FLAG_GRANT_READ_URI_PERMISSION
    ) == PackageManager.PERMISSION_GRANTED
}
