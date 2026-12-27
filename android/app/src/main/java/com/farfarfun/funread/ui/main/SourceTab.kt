package com.farfarfun.funread.ui.main

import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

abstract class SourceTab(private val table: String) : ReaderTab() {
    private var observer: Job? = null

    override fun settings(): Map<String, Any> {
        observer?.cancel()
        observer = lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                appDb.changes(table).collect {
                    val store = withContext(IO) { appDb.readHandle() }
                    channel.invokeMethod("update", mapOf("store" to store, "revision" to appDb.revision(table)))
                }
            }
        }
        return mapOf("eInk" to AppConfig.isEInkMode)
    }

    protected fun current(call: MethodCall) =
        call.argument<Number>("revision")?.toLong() == appDb.revision(table)

    protected suspend fun <T> selected(call: MethodCall, read: (String) -> T?): T? = withContext(IO) {
        val key = requireNotNull(call.argument<String>("key"))
        synchronized(appDb) { if (current(call)) read(key) else null }
    }

    override fun onPause() {
        channel.invokeMethod("blur", null)
        super.onPause()
    }
}
