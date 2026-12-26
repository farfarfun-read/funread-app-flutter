package com.farfarfun.funread.base

import android.os.Build
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.activity.OnBackPressedCallback
import androidx.activity.OnBackPressedDispatcherOwner
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.ui.main.MainFragmentInterface
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

abstract class ReaderTab(page: String) : ReaderPane(page), MainFragmentInterface {
    override val position: Int? get() = arguments?.getInt("position")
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
            view?.post { (activity as? BaseActivity<*>)?.setupSystemBar() }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
