package com.farfarfun.funread.base

import android.os.Build
import android.os.Bundle
import android.view.View
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.activity.OnBackPressedCallback
import androidx.activity.OnBackPressedDispatcherOwner
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// Flutter paints focus on its controls. Android would tint the whole host view.
internal fun View.useFlutterFocusHighlight() {
    if (Build.VERSION.SDK_INT >= 26) defaultFocusHighlightEnabled = false
}

abstract class ReaderPane(private val page: String) : FlutterFragment() {
    init {
        requireArguments().putBoolean(ARG_SHOULD_AUTOMATICALLY_HANDLE_ON_BACK_PRESSED, true)
    }

    private var releasePicker: (() -> Unit)? = null
    private val pickerBack = object : OnBackPressedCallback(true) {
        override fun handleOnBackPressed() {
            channel.invokeMethod("dismissPicker", null)
        }
    }

    protected fun capturePickerBack(dialog: android.app.Dialog?) {
        releasePicker?.invoke()
        val owner = (dialog as? OnBackPressedDispatcherOwner) ?: requireActivity()
        owner.onBackPressedDispatcher.addCallback(pickerBack)
        releasePicker = { pickerBack.remove() }
        // The picker is a Flutter route in the host window, not a separate Android dialog.
        if (Build.VERSION.SDK_INT >= 33) {
            val dispatcher = view?.findOnBackInvokedDispatcher() ?: return
            val callback = OnBackInvokedCallback { pickerBack.handleOnBackPressed() }
            dispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_OVERLAY, callback)
            releasePicker = {
                dispatcher.unregisterOnBackInvokedCallback(callback)
                pickerBack.remove()
            }
        }
    }

    protected fun releasePickerBack() {
        releasePicker?.invoke()
        releasePicker = null
    }

    internal fun pickNumber(
        title: Int, range: IntRange, initial: Int, default: Int? = null, select: (Int) -> Unit
    ) {
        if (releasePicker != null) return
        val host = requireView()
        val args = mapOf(
            "min" to range.first, "max" to range.last, "value" to initial.coerceIn(range),
            "title" to getString(title), "ink" to AppConfig.isEInkMode,
            "neutral" to if (default == null) "" else getString(R.string.btn_default_s),
            "background" to requireContext().getColor(R.color.background_card)
        )
        capturePickerBack((parentFragment as? androidx.fragment.app.DialogFragment)?.dialog)
        channel.invokeMethod("number", args, object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (view !== host) return
                releasePickerBack()
                if (result == "reset" && default != null) select(default)
                if (result is Int && result in range) select(result)
            }
            override fun error(code: String, message: String?, details: Any?) = success(null)
            override fun notImplemented() = success(null)
        })
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        view.useFlutterFocusHighlight()
    }

    override fun onDestroyView() {
        releasePickerBack()
        super.onDestroyView()
    }

    override fun getInitialRoute() = "/$page"
    override fun getRenderMode() = RenderMode.texture

    protected lateinit var channel: MethodChannel
    protected abstract val labels: Map<String, Int>
    protected open fun settings(): Map<String, Any> = emptyMap()
    protected abstract suspend fun handle(call: MethodCall): Any?

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = requireContext().readerChannel(
            flutterEngine, lifecycleScope, page, labels, ::settings
        ) { call ->
            if (call.method == "pickOption") ReaderChoiceDialog.pick(childFragmentManager, call)
            else handle(call)
        }
    }

    protected open val restoreSystemBars = true

    override fun onResume() {
        super.onResume()
        // Flutter attaches its own system bar defaults to the host window.
        if (restoreSystemBars && parentFragment !is androidx.fragment.app.DialogFragment &&
            parentFragment?.parentFragment !is androidx.fragment.app.DialogFragment
        ) {
            view?.post { (activity as? BaseActivity)?.setupSystemBar() }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
