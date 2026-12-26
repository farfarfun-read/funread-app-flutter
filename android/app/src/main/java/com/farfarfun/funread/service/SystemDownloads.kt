package com.farfarfun.funread.service

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import androidx.core.content.FileProvider
import com.farfarfun.funread.api.DownloadFile
import com.farfarfun.funread.api.DownloadRow
import com.farfarfun.funread.api.DownloadStore
import com.farfarfun.funread.constant.AppConst
import java.io.File

internal class SystemDownloads(private val context: Context) : DownloadStore {
    private val manager = context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
    private val prefs = context.getSharedPreferences("system_downloads", Context.MODE_PRIVATE)

    override fun restoreIds() = prefs.getStringSet("active", null).orEmpty()
        .mapNotNull { it.toLongOrNull()?.takeIf { id -> id > 0 } }.toSet()

    override fun saveIds(ids: Set<Long>) {
        prefs.edit().putStringSet("active", ids.mapTo(mutableSetOf()) { it.toString() }).apply()
    }

    override fun enqueue(file: DownloadFile): Long {
        val request = DownloadManager.Request(Uri.parse(file.url))
            .setTitle(file.name)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_HIDDEN)
            // DownloadManager appends an encoded URI path. Preserve literal %, # and + in the name.
            .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, Uri.encode(file.name))
        return manager.enqueue(request)
    }

    override fun query(ids: Set<Long>): Map<Long, DownloadRow> {
        val query = DownloadManager.Query().setFilterById(*ids.toLongArray())
        val rows = mutableMapOf<Long, DownloadRow>()
        checkNotNull(manager.query(query)).use { cursor ->
            val id = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_ID)
            val url = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_URI)
            val title = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TITLE)
            val status = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)
            val received = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
            val total = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
            while (cursor.moveToNext()) {
                val source = cursor.getString(url) ?: continue
                val name = cursor.getString(title) ?: continue
                rows[cursor.getLong(id)] = DownloadRow(
                    DownloadFile(source, name), cursor.getInt(status), cursor.getLong(received), cursor.getLong(total)
                )
            }
        }
        return rows
    }

    override fun remove(id: Long) {
        manager.remove(id)
    }

    override fun fileUri(id: Long): Uri? {
        val uri = manager.getUriForDownloadedFile(id) ?: return null
        return when (uri.scheme) {
            "content" -> uri
            "file" -> FileProvider.getUriForFile(context, AppConst.authority, File(checkNotNull(uri.path)))
            else -> null
        }
    }
}
