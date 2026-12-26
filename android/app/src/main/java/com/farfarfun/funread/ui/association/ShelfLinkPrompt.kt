package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

abstract class ShelfLinkPrompt : BaseDialogFragment(R.layout.flutter_shelf_link) {
    private var loading = true
    private val panel get() = childFragmentManager.findFragmentById(R.id.shelf_link) as? Panel

    protected fun showPrompt() {
        if (panel == null) {
            childFragmentManager.beginTransaction().add(R.id.shelf_link, Panel()).commitNow()
        }
    }

    protected fun updateLoading(value: Boolean) {
        loading = value
        panel?.update(value)
    }

    class Panel : ReaderPane("shelfLink") {
        private val host get() = requireParentFragment() as ShelfLinkPrompt
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("title" to R.string.add_to_bookshelf)
        override fun settings() = mapOf("loading" to host.loading)

        fun update(loading: Boolean) {
            if (isAdded && flutterEngine != null) channel.invokeMethod("loading", loading)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> host.requireView().findViewById<android.view.View>(R.id.shelf_link).run {
                    layoutParams = layoutParams.also { it.height = (call.arguments as Int).dpToPx() }
                }
                "cancel" -> if (host.dialog?.isShowing == true) host.dismiss()
                else -> error("Unknown shelf link action")
            }
            return null
        }
    }
}
