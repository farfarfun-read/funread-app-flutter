package com.farfarfun.funread

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Environment
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals

@Suppress("DEPRECATION")
internal fun offlineComponents(): String = buildString {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val pkg = context.packageName
    val pm = context.packageManager
    val prefix = "com.farfarfun.funread"
    for ((suffix, name) in listOf(
        "readerProvider" to "$prefix.api.ReaderProvider",
        "fileProvider" to "androidx.core.content.FileProvider",
        "androidx-startup" to "androidx.startup.InitializationProvider"
    )) {
        val authority = "$pkg.$suffix"
        val provider = checkNotNull(pm.resolveContentProvider(authority, PackageManager.GET_META_DATA))
        assertEquals(name, provider.name)
        check(provider.packageName == pkg && provider.enabled && !provider.exported)
        check(provider.readPermission == null && provider.writePermission == null)
        assertEquals(suffix == "fileProvider", provider.grantUriPermissions)
        val keys = provider.metaData?.keySet().orEmpty().sorted()
        check("androidx.emoji2.text.EmojiCompatInitializer" !in keys)
        appendLine("$authority $name grant=${provider.grantUriPermissions} metadata=$keys")
    }
    val media = pm.queryBroadcastReceivers(Intent(Intent.ACTION_MEDIA_BUTTON).setPackage(pkg), 0)
        .single { it.activityInfo.name == "$prefix.receiver.MediaButtonReceiver" }.activityInfo
    check(media.enabled && media.exported && media.permission == null)
    appendLine("${media.name} exported=${media.exported} permission=${media.permission}")
    val playback = listOf("TTSReadAloudService", "HttpReadAloudService", "AudioPlayService")
    val sync = listOf("CacheBookService", "ExportBookService", "CheckSourceService", "WebService", "DownloadService")
    for (name in playback + sync + "WebTileService") {
        val service = pm.getServiceInfo(ComponentName(pkg, "$prefix.service.$name"), 0)
        val tile = name == "WebTileService"
        check(service.enabled && service.exported == tile)
        assertEquals(if (tile) "android.permission.BIND_QUICK_SETTINGS_TILE" else null, service.permission)
        val expected = when (name) {
            in playback -> ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            in sync -> ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            else -> 0
        }
        assertEquals(expected, service.foregroundServiceType)
        appendLine("$name type=$expected exported=${service.exported} permission=${service.permission}")
    }
    val peer = instrumentation.context
    val uid = peer.applicationInfo.uid
    check(uid != context.applicationInfo.uid)
    val read = Intent.FLAG_GRANT_READ_URI_PERMISSION
    val write = Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    val resolver = context.contentResolver
    val payload = "临时分享 😀".toByteArray()
    for ((root, directory) in listOf(
        "share" to context.filesDir, "cache" to context.cacheDir,
        "external_files" to checkNotNull(context.getExternalFilesDir(null)),
        "external_cache" to checkNotNull(context.externalCacheDir),
        "external_storage_root" to Environment.getExternalStorageDirectory()
    )) {
        val file = File.createTempFile("CI 雪 +", ".txt", directory)
        try {
            val uri = FileProvider.getUriForFile(context, "$pkg.fileProvider", file)
            assertEquals(root, uri.pathSegments.first())
            assertEquals(file.name, uri.lastPathSegment)
            assertEquals("text/plain", resolver.getType(uri))
            checkNotNull(resolver.openOutputStream(uri)).use { it.write(payload) }
            checkNotNull(resolver.openInputStream(uri)).use { check(payload.contentEquals(it.readBytes())) }
            checkNotNull(resolver.query(uri, null, null, null, null)).use {
                check(it.moveToFirst())
                assertEquals(file.name, it.getString(it.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME)))
                assertEquals(payload.size.toLong(), it.getLong(it.getColumnIndexOrThrow(OpenableColumns.SIZE)))
            }
            fun granted(flag: Int) = context.checkUriPermission(uri, -1, uid, flag) == PackageManager.PERMISSION_GRANTED
            check(!granted(read) && !granted(write))
            try {
                context.grantUriPermission(peer.packageName, uri, read)
                check(granted(read) && !granted(write))
            } finally {
                context.revokeUriPermission(uri, read)
            }
            check(!granted(read) && !granted(write))
            appendLine("$root text/plain ${payload.size} denied/read-only/revoked")
        } finally {
            check(file.delete())
        }
    }
    val outside = File(context.noBackupFilesDir, "CI not shared.txt")
    val error = runCatching { FileProvider.getUriForFile(context, "$pkg.fileProvider", outside) }.exceptionOrNull()
    check(error is IllegalArgumentException)
    appendLine("noBackup denied")
}
