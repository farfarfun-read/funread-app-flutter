package com.farfarfun.funread

import android.os.SystemClock
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.ui.book.import.local.ImportBookActivity
import com.farfarfun.funread.ui.book.import.remote.RemoteBookActivity
import com.farfarfun.funread.ui.book.import.remote.RemoteBookViewModel
import java.io.File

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
