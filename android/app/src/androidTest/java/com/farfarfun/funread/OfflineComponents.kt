package com.farfarfun.funread

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.IntentFilter
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import com.farfarfun.funread.utils.resizeAndRecycle
import com.farfarfun.funread.utils.stackBlur
import java.nio.ByteBuffer
import android.os.Environment
import android.provider.OpenableColumns
import android.view.KeyEvent
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.LauncherIconHelp
import com.farfarfun.funread.utils.defaultSharedPreferences
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals

@Suppress("DEPRECATION")
internal fun offlineComponents(upgrade: Boolean): String = buildString {
    append(bitmapFilters())
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val pkg = context.packageName
    val pm = context.packageManager
    val prefix = "com.farfarfun.funread"
    val welcome = ComponentName(pkg, "$prefix.ui.welcome.WelcomeActivity")
    val alternate = ComponentName(pkg, "$prefix.ui.welcome.Launcher1")
    val components = listOf(welcome, alternate)
    val previous = components.associateWith(pm::getComponentEnabledSetting)
    val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(pkg)
    fun entry(): ComponentName {
        val info = pm.queryIntentActivities(launcher, 0).single().activityInfo
        check(info.exported && info.packageName == pkg)
        val component = ComponentName(pkg, info.name)
        assertEquals(component, pm.getLaunchIntentForPackage(pkg)?.component)
        return component
    }
    val first = entry()
    assertEquals(welcome, first)
    val icons = if (upgrade) {
        val rows = org.json.JSONArray(checkNotNull(com.farfarfun.funread.model.NativeCore.settingsLayout("theme", 26)))
        val choices = (0 until rows.length()).map { rows.getJSONObject(it) }
            .single { it.optString("key") == "launcherIcon" }.getJSONArray("values")
        List(choices.length()) { choices.getString(it) }
    } else {
        context.resources.getStringArray(context.resources.getIdentifier("icons", "array", pkg)).toList()
    }
    assertEquals(listOf("ic_launcher", "launcher1"), icons)
    try {
        for ((value, expected) in listOf(
            icons[1] to alternate, null to alternate, "" to alternate, "LAUNCHER1" to alternate,
            "missing" to welcome, icons[1] to alternate, icons[0] to welcome
        )) {
            LauncherIconHelp.changeIcon(value)
            assertEquals(expected, entry())
            val icon = pm.getActivityInfo(expected, 0).iconResource
            if (expected == alternate) assertEquals("launcher1", context.resources.getResourceEntryName(icon))
            appendLine("launcher $value ${expected.className} ${context.resources.getResourceEntryName(icon)}")
        }
    } finally {
        for ((component, state) in previous) {
            pm.setComponentEnabledSetting(component, state, PackageManager.DONT_KILL_APP)
        }
        assertEquals(first, entry())
        assertEquals(previous, components.associateWith(pm::getComponentEnabledSetting))
    }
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
        val metadata = if (suffix == "androidx-startup") {
            val shared = listOf(
                "androidx.lifecycle.ProcessLifecycleInitializer", "androidx.profileinstaller.ProfileInstallerInitializer",
                "okhttp3.internal.platform.PlatformInitializer"
            )
            val removed = listOf("com.king.logx.initialize.LogXInitializer", "splitties.init.AppCtxInitializer")
            val expected = if (upgrade) shared else (shared + removed).sorted()
            assertEquals(expected, keys)
            instrumentation.sendStatus(2, android.os.Bundle().apply {
                putString(android.app.Instrumentation.REPORT_KEY_STREAMRESULT, "\n$authority metadata=$keys\n")
            })
            "shared=$shared originalOnly=$removed"
        } else keys.toString()
        appendLine("$authority $name grant=${provider.grantUriPermissions} metadata=$metadata")
    }
    val media = pm.queryBroadcastReceivers(Intent(Intent.ACTION_MEDIA_BUTTON).setPackage(pkg), 0)
        .single { it.activityInfo.name == "$prefix.receiver.MediaButtonReceiver" }.activityInfo
    check(media.enabled && media.exported && media.permission == null)
    appendLine("${media.name} exported=${media.exported} permission=${media.permission}")
    append(mediaBroadcasts(context))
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

private fun bitmapFilters() = buildString {
    val w = 13
    val h = 7
    val pixels = IntArray(w * h) { i ->
        (i * 23 shl 24) or ((i * 0x1278f) and 0xffffff)
    }
    fun source() = Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
    fun record(name: String, image: Bitmap) {
        val bytes = ByteBuffer.allocate(image.byteCount)
        image.copyPixelsToBuffer(bytes)
        appendLine("$name ${image.width}x${image.height} ${bytes.array().contentToString()}")
        image.recycle()
    }
    for ((x, y) in listOf(1 to 1, 4 to 9, w to h, 27 to 15)) {
        val input = source()
        val resized = input.resizeAndRecycle(x, y)
        check(input.isRecycled)
        record("resize", resized)
    }
    val input = source()
    for (r in listOf(1, 3, 8, 17, 25)) record("blur $r", input.stackBlur(r))
    check(!input.isRecycled)
    for (r in listOf(0, 26)) {
        check(runCatching { input.stackBlur(r) }.exceptionOrNull() is IllegalArgumentException)
    }
    input.recycle()
}

private fun mediaBroadcasts(context: Context): String = buildString {
    val prefs = context.defaultSharedPreferences
    val saved = listOf("readAloudByMediaButton", "mediaButtonPerNext").associateWith { prefs.all[it] }
    // A lower-priority receiver runs only if the manifest receiver did not abort delivery.
    val tail = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            resultCode = 1
        }
    }
    val filter = IntentFilter(Intent.ACTION_MEDIA_BUTTON).apply { priority = -1 }
    ContextCompat.registerReceiver(context, tail, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
    try {
        check(prefs.edit().putBoolean("readAloudByMediaButton", false)
            .putBoolean("mediaButtonPerNext", false).commit())
        fun send(event: KeyEvent?) {
            val intent = Intent(Intent.ACTION_MEDIA_BUTTON).setPackage(context.packageName)
            if (event != null) intent.putExtra(Intent.EXTRA_KEY_EVENT, event)
            val result = LinkedBlockingQueue<Int>()
            context.sendOrderedBroadcast(intent, null, object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    result.add(resultCode)
                }
            }, null, 0, null, null)
            val delivered = result.poll(10, TimeUnit.SECONDS)
            assertEquals("media key $event", if (event == null) 1 else 0, delivered)
            appendLine("media code=${event?.keyCode} action=${event?.action} tail=$delivered")
        }
        send(null)
        for (code in listOf(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PREVIOUS, KeyEvent.KEYCODE_MEDIA_NEXT)) {
            send(KeyEvent(KeyEvent.ACTION_DOWN, code))
            send(KeyEvent(KeyEvent.ACTION_UP, code))
        }
    } finally {
        context.unregisterReceiver(tail)
        check(prefs.edit().apply {
            saved.forEach { (key, value) -> if (value == null) remove(key) else putBoolean(key, value as Boolean) }
        }.commit())
    }
}
