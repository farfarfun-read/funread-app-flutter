package com.farfarfun.funread.base

import android.content.DialogInterface
import androidx.core.os.bundleOf
import androidx.fragment.app.FragmentManager
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.filletBackground
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred

class ReaderChoiceDialog : ReaderListDialog(fullWidth = true) {
    private val result = CompletableDeferred<Int?>()
    private val items get() = requireNotNull(requireArguments().getStringArrayList("items"))
    private var selection: Int? = null

    companion object {
        suspend fun pick(manager: FragmentManager, call: MethodCall): Int? {
            val tag = "readerChoice"
            if (manager.isStateSaved || manager.findFragmentByTag(tag) != null) return null
            val choices = call.argument<List<String>>("items") ?: return null
            val dialog = ReaderChoiceDialog()
            dialog.arguments = bundleOf(
                "title" to call.argument<String>("title"),
                "items" to ArrayList(choices),
                "selected" to (call.argument<Int>("selected") ?: -2)
            )
            dialog.showNow(manager, tag)
            return dialog.result.await()
        }
    }

    override fun onStart() {
        if (!AppConfig.isEInkMode) dialog?.window?.run {
            setBackgroundDrawable(requireContext().filletBackground)
            decorView.clipToOutline = true
        }
        super.onStart()
        val radio = requireArguments().getInt("selected", -2) != -2
        resize((if (radio) 110 else 62) + items.size * 48)
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        result.complete(selection)
    }

    override fun panel() = Panel()

    class Panel : ReaderPane("readerChoice") {
        private val host get() = requireParentFragment() as ReaderChoiceDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = emptyMap<String, Int>()

        override fun settings() = mapOf(
            "title" to host.requireArguments().getString("title").orEmpty(),
            "items" to host.items,
            "selected" to host.requireArguments().getInt("selected", -2)
        )

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "pick" -> {
                    val index = call.arguments as? Int ?: return
                    if (index !in host.items.indices) return
                    host.selection = index
                    host.dismissAllowingStateLoss()
                }
                "cancel" -> host.dismissAllowingStateLoss()
            }
        }
    }
}
