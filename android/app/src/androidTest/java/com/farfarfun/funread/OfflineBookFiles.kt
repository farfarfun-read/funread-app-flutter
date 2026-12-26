package com.farfarfun.funread

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Bundle
import android.os.Environment
import android.os.SystemClock
import androidx.activity.result.ActivityResult
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.book.import.local.ImportBookActivity
import com.farfarfun.funread.ui.book.import.remote.RemoteBookActivity
import com.farfarfun.funread.ui.book.import.remote.RemoteBookViewModel
import com.farfarfun.funread.ui.file.FileManageActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.EncodeHintType
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import com.google.zxing.qrcode.QRCodeWriter
import com.farfarfun.funread.model.NativeCore
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

// The original picker can expose a list row as plain text with no ACTION_CLICK.
private fun pickOption(label: String) {
    val phase = InstrumentationRegistry.getArguments().getString("phase")
    if (phase == null || phase == "upgrade") return clickLabel(label)
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val automation = instrumentation.uiAutomation
    val deadline = SystemClock.elapsedRealtime() + 5000
    var lastBounds: android.graphics.Rect? = null
    do {
        val node = automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)
            ?.firstOrNull { it.isVisibleToUser && it.text?.toString() == label }
        if (node != null) {
            val bounds = android.graphics.Rect().also { node.getBoundsInScreen(it) }
            // Android exposes the original bottom sheet while it is still sliding into place.
            if (!bounds.isEmpty && bounds == lastBounds) {
                val now = SystemClock.uptimeMillis()
                for (action in listOf(android.view.MotionEvent.ACTION_DOWN, android.view.MotionEvent.ACTION_UP)) {
                    val event = android.view.MotionEvent.obtain(now, SystemClock.uptimeMillis(), action,
                        bounds.exactCenterX(), bounds.exactCenterY(), 0)
                    try {
                        instrumentation.sendPointerSync(event)
                    } finally {
                        event.recycle()
                    }
                }
                return
            }
            lastBounds = bounds
        }
        if (android.os.Build.VERSION.SDK_INT >= 33) automation.clearCache()
        SystemClock.sleep(100)
    } while (SystemClock.elapsedRealtime() < deadline)
    error("Missing picker row: $label")
}

private fun pickResult(intent: Intent, interact: () -> Unit): ActivityResult {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val started = SystemClock.elapsedRealtime()
    val results = LinkedBlockingQueue<ActivityResult>()
    val name = intent.component?.shortClassName
    var launched = 0L
    var returned = 0L
    val result = ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
        lateinit var launcher: ActivityResultLauncher<Intent>
        scenario.onActivity { host ->
            launcher = host.activityResultRegistry.register("ci-picker", ActivityResultContracts.StartActivityForResult()) {
                results.add(it)
            }
            launcher.launch(intent)
        }
        launched = SystemClock.elapsedRealtime()
        try {
            interact()
            checkNotNull(results.poll(15, TimeUnit.SECONDS)) { "No result from $name" }.also {
                returned = SystemClock.elapsedRealtime()
            }
        } finally {
            instrumentation.runOnMainSync { launcher.unregister() }
        }
    }
    val closed = SystemClock.elapsedRealtime()
    instrumentation.sendStatus(2, Bundle().apply {
        putString(android.app.Instrumentation.REPORT_KEY_STREAMRESULT,
            "\n$name launch=${launched - started}ms interact+result=${returned - launched}ms close=${closed - returned}ms\n")
    })
    return result
}

@Suppress("DEPRECATION")
internal fun filePickerFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val folder = File(Environment.getExternalStorageDirectory(), "00 CI Picker")
    check(folder.mkdir())
    try {
        val book = File(folder, "CI 雪.txt")
        book.writeText("书籍")
        File(folder, "CI.zip").writeText("disabled")
        for (directory in listOf(false, true)) {
            val contract = HandleFileContract()
            val intent = contract.createIntent(context) {
                mode = if (directory) HandleFileContract.DIR else HandleFileContract.FILE
                allowExtensions = arrayOf("txt")
                requestCode = 131
                value = "CI picker"
            }
            val result = pickResult(intent) {
                val option = context.getString(if (directory) R.string.app_folder_picker else R.string.app_file_picker)
                expectVisible(option)
                if (!directory) capture("fileActions")
                pickOption(option)
                expectVisible(folder.name)
                clickLabel(folder.name)
                expectVisible(book.name, "CI.zip", "..")
                if (!directory) clickLabel(book.name)
                capture(if (directory) "folderPicker" else "filePicker")
                clickLabel(context.getString(R.string.ok))
            }
            check(result.resultCode == Activity.RESULT_OK)
            val selected = contract.parseResult(result.resultCode, result.data)
            check(selected.requestCode == 131 && selected.value == "CI picker")
            check(selected.uri?.path == (if (directory) folder else book).path)
        }
        for (valid in listOf(true, false)) {
            val contract = HandleFileContract()
            val intent = contract.createIntent(context) { mode = HandleFileContract.DIR_SYS }
            val result = pickResult(intent) {
                val manual = context.getString(R.string.manual_input)
                expectVisible(manual)
                clickLabel(manual)
                expectVisible(context.getString(R.string.enter_directory_path))
                if (valid) capture("manualPath")
                changeField("", if (valid) folder.path else book.path)
                clickLabel(context.getString(R.string.ok), ignoreCase = true)
            }
            val selected = contract.parseResult(result.resultCode, result.data)
            check(selected.uri?.path == if (valid) folder.path else null)
            check(result.resultCode == if (valid) Activity.RESULT_OK else Activity.RESULT_CANCELED)
            check(folder.list()?.sorted() == listOf("CI 雪.txt", "CI.zip"))
        }
        val payload = "https://offline.invalid/reader?name=雪"
        fun writePng(name: String, bitmap: Bitmap): File {
            val out = File(folder, name)
            try {
                out.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
                return out
            } finally {
                bitmap.recycle()
            }
        }
        // The scan input comes from a different encoder than the installed Flutter app.
        val bits = QRCodeWriter().encode(payload, BarcodeFormat.QR_CODE, 360, 360,
            mapOf(EncodeHintType.CHARACTER_SET to "UTF-8", EncodeHintType.ERROR_CORRECTION to "H", EncodeHintType.MARGIN to 1))
        val pixels = IntArray(360 * 360) { if (bits[it % 360, it / 360]) Color.BLACK else Color.WHITE }
        val image = writePng("CI.png", Bitmap.createBitmap(pixels, 360, 360, Bitmap.Config.ARGB_8888))
        if (InstrumentationRegistry.getArguments().getString("phase") in listOf(null, "upgrade")) {
            for (high in listOf(true, false)) {
                val shared = checkNotNull(NativeCore.shareQr(payload, high))
                check(shared.size == 640 * 640)
                val bitmap = BinaryBitmap(HybridBinarizer(RGBLuminanceSource(640, 640, shared)))
                check(QRCodeReader().decode(bitmap).text == payload)
            }
        }
        val blank = writePng("No QR.png", Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.WHITE)
        })
        val scanner = QrCodeResult()
        val title = context.getString(R.string.scan_qr_code)
        for (file in listOf(image, blank, null)) {
            val scan = scanner.createIntent(context, null)
            val result = pickResult(scan) {
                expectVisible(title)
                if (file == image) capture("qrScan")
                if (file == null) {
                    InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
                } else {
                    clickLabel(context.getString(R.string.gallery), ignoreCase = true)
                    val filePicker = context.getString(R.string.app_file_picker)
                    expectVisible(context.getString(R.string.sys_image_picker), filePicker)
                    pickOption(filePicker)
                    expectVisible(folder.name)
                    clickLabel(folder.name)
                    expectVisible(image.name, blank.name)
                    clickLabel(file.name)
                    clickLabel(context.getString(R.string.ok))
                }
            }
            val expectedCode = if (file == null) Activity.RESULT_CANCELED else Activity.RESULT_OK
            check(result.resultCode == expectedCode)
            val value = scanner.parseResult(result.resultCode, result.data)
            check(value == if (file == image) payload else null)
        }
    } finally {
        folder.deleteRecursively()
    }
}

internal fun fileManagerFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val root = checkNotNull(context.getExternalFilesDir(null)?.parentFile)
    val folder = File(root, "CI Manager")
    check(folder.mkdir())
    try {
        val child = File(folder, "CI Nested")
        check(child.mkdir())
        val first = File(folder, "CI 10.txt")
        val second = File(folder, "CI 2.txt")
        first.writeText("雪😀")
        second.writeText("keep")
        File(child, "inside.txt").writeText("child")
        ActivityScenario.launch(FileManageActivity::class.java).use {
            expectVisible(folder.name)
            clickLabel(folder.name)
            expectVisible("..", child.name, first.name, second.name)
            val labels = visibleText(checkNotNull(instrumentation.uiAutomation.rootInActiveWindow))
            check(labels.indexOf(child.name) < labels.indexOf(first.name) && labels.indexOf(first.name) < labels.indexOf(second.name))
            capture("fileManager")
            clickLabel(child.name)
            expectVisible("inside.txt", absent = second.name)
            clickLabel("..")
            expectVisible(first.name, second.name, absent = "inside.txt")
            clickLabel(first.name, hold = true)
            val delete = context.getString(R.string.delete)
            expectVisible(delete)
            clickLabel(delete)
            expectVisible(second.name, absent = first.name)
            check(!first.exists() && second.readText() == "keep")
            clickLabel("root")
            expectVisible(folder.name, absent = second.name)
        }
    } finally {
        folder.deleteRecursively()
    }
}

internal fun bookFilesFixture(remote: Boolean, capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val previousTree = AppConfig.defaultBookTreeUri
    val previousPath = AppConfig.importBookPath
    val root = File(context.cacheDir, "CI Books")
    check(root.mkdir())
    val first = "CI 2.txt"
    val second = "CI 10.txt"
    val folder = "CI Folder"
    val version = "webDavBookHelpVersion"
    val help = LocalConfig.getInt(version, 0)
    val hadHelp = LocalConfig.contains(version)
    fun select() {
        fun count(size: Int) = context.getString(
            if (size == 2) R.string.select_cancel_count else R.string.select_all_count, size, 2)
        expectVisible(first, second, folder, count(0), absent = ".hidden.txt")
        val labels = visibleText(checkNotNull(instrumentation.uiAutomation.rootInActiveWindow))
        check(labels.indexOf(folder) < labels.indexOf(first) && labels.indexOf(first) < labels.indexOf(second))
        clickLabel(first)
        expectVisible(count(1))
        capture(if (remote) "remoteFiles" else "localFiles")
        clickLabel(count(1))
        expectVisible(count(2))
        clickLabel(context.getString(R.string.revert_selection))
        expectVisible(count(0))
        clickLabel(count(0))
        expectVisible(count(2))
        clickLabel(count(2))
        expectVisible(count(0))
    }
    try {
        AppConfig.defaultBookTreeUri = root.absolutePath
        if (!remote) {
            AppConfig.importBookPath = root.absolutePath
            val child = File(root, folder)
            check(child.mkdir())
            for (file in listOf(File(root, second), File(root, first), File(root, ".hidden.txt"), File(child, "inside.txt"))) {
                file.writeText("第一章\nCI 雪😀")
                check(file.setLastModified(1700000000000L))
            }
            ActivityScenario.launch(ImportBookActivity::class.java).use { scenario ->
                select()
                clickLabel(folder)
                expectVisible("inside.txt", absent = second)
                scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
                expectVisible(first, second, absent = "inside.txt")
                scenario.filterManager("CI 10")
                expectVisible(second, absent = first)
            }
        } else {
            check(LocalConfig.edit().putInt(version, 1).commit())
            ActivityScenario.launch(RemoteBookActivity::class.java).use { scenario ->
                val rows = listOf(
                    RemoteBook(second, "/10", 1024, 1600000000000L, "txt"),
                    RemoteBook(folder, "/folder/", 0, 0),
                    RemoteBook(first, "/2", 123, 1700000000000L, "txt"),
                    RemoteBook("On shelf.epub", "/3", 2032, 1500000000000L, "epub", true)
                )
                val deadline = SystemClock.elapsedRealtime() + 10000
                var injected = false
                while (!injected && SystemClock.elapsedRealtime() < deadline) {
                    scenario.onActivity {
                        val model = ViewModelProvider(it)[RemoteBookViewModel::class.java]
                        model.dataCallback?.let { callback ->
                            callback.setItems(rows)
                            injected = true
                        }
                    }
                    if (!injected) SystemClock.sleep(50)
                }
                check(injected)
                expectVisible("On shelf.epub")
                select()
                scenario.filterManager("CI 10")
                expectVisible(second, absent = first)
            }
        }
    } finally {
        AppConfig.importBookPath = previousPath
        AppConfig.defaultBookTreeUri = previousTree
        if (remote) LocalConfig.edit().apply {
            if (hadHelp) putInt(version, help) else remove(version)
        }.commit()
        root.deleteRecursively()
    }
}
