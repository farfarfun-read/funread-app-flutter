package com.farfarfun.funread.base

import android.os.Bundle
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// A tab owns its subscriptions and activity results. Its parent owns the Flutter view.
abstract class ReaderTab : Fragment() {
    protected lateinit var channel: MethodChannel
    protected abstract val labels: Map<String, Int>
    protected open fun settings(): Map<String, Any> = emptyMap()
    protected abstract suspend fun handle(call: MethodCall): Any?

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pane = requireParentFragment() as ReaderPane
        channel = requireContext().readerChannel(
            checkNotNull(pane.flutterEngine), lifecycleScope, checkNotNull(tag), labels, ::settings, ::handle
        )
    }

    override fun onDestroy() {
        channel.setMethodCallHandler(null)
        super.onDestroy()
    }
}
