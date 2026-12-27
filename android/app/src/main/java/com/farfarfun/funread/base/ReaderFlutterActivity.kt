package com.farfarfun.funread.base

import android.content.Context
import android.os.Bundle
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.lib.theme.elevation
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

abstract class ReaderFlutterActivity(private val page: String) : FlutterFragmentActivity() {
    protected lateinit var channel: MethodChannel

    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(AppContextWrapper.wrap(newBase, AppConfig.isNightTheme))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        observeReaderTheme()
    }

    override fun onPostResume() {
        super.onPostResume()
        supportFragmentManager.fragments.filterIsInstance<FlutterFragment>().firstOrNull()?.view?.useFlutterFocusHighlight()
    }

    override fun getInitialRoute() = "/$page"

    protected abstract val labels: Map<String, Int>
    protected open fun settings(): Map<String, Any> = emptyMap()
    protected abstract suspend fun handle(call: MethodCall): Any?

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = readerChannel(flutterEngine, lifecycleScope, page, labels, ::settings, ::handle)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

internal fun Context.readerChannel(
    engine: FlutterEngine,
    scope: CoroutineScope,
    page: String,
    labels: Map<String, Int>,
    settings: () -> Map<String, Any> = { emptyMap() },
    handle: suspend (MethodCall) -> Any?
): MethodChannel {
    return MethodChannel(engine.dartExecutor.binaryMessenger, "funread/$page").apply {
        setMethodCallHandler { call, result ->
            scope.launch {
                try {
                    val data = if (call.method == "config") {
                        val palette = ThemeConfig.palette
                        val strings = mapOf(
                            "delete" to R.string.delete, "retry" to R.string.retry,
                            "ok" to R.string.ok, "cancel" to R.string.cancel
                        ) + labels
                        mapOf(
                            "background" to palette.background, "primary" to palette.primary,
                            // The toolbar context can be dark while the content uses day resources.
                            "text" to this@readerChannel.getColor(R.color.primaryText),
                            "divider" to this@readerChannel.getColor(R.color.bg_divider_line),
                            "secondary" to this@readerChannel.getColor(R.color.secondaryText),
                            "elevation" to (elevation / resources.displayMetrics.density).toDouble(),
                            "groupIcon" to if ("group" in labels) drawableBytes(R.drawable.ic_groups) else null,
                            "navigation" to palette.navigationBar,
                            "accent" to palette.accent,
                            "labels" to strings.mapValues { getString(it.value) }
                        ) + settings()
                    } else handle(call)
                    result.success(if (data == Unit) null else data)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    result.error(page, e.localizedMessage, null)
                }
            }
        }
    }
}
