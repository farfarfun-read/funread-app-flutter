package com.farfarfun.funread.base

import android.content.DialogInterface
import androidx.core.os.bundleOf
import androidx.fragment.app.FragmentManager
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.filletBackground
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred

class ReaderChoiceDialog : ReaderListDialog(fullWidth = true) {
    private val result = CompletableDeferred<Any?>()
    private val items get() = requireNotNull(requireArguments().getStringArrayList("items"))
    private var selection: Any? = null

    companion object {
        suspend fun pick(manager: FragmentManager, call: MethodCall): Any? {
            val tag = "readerChoice"
            if (manager.isStateSaved || manager.findFragmentByTag(tag) != null) return null
            val choices = call.argument<List<String>>("items")
            val initial = call.argument<String>("initial")
            if ((choices == null) == (initial == null)) return null
            val dialog = ReaderChoiceDialog()
            dialog.arguments = bundleOf(
                "title" to call.argument<String>("title"),
                "items" to ArrayList(choices.orEmpty()),
                "initial" to initial,
                "hint" to call.argument<String>("hint"),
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
        if (requireArguments().getString("initial") != null) {
            setLayout(0.95f, 150.dpToPx())
            return
        }
        val radio = requireArguments().getInt("selected", -2) != -2
        val title = when {
            requireArguments().getString("title").isNullOrEmpty() -> 0
            radio -> 54
            else -> 56
        }
        resize(8 + title + (if (radio) 48 else 0) + items.size * 48)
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

        override fun settings() = buildMap<String, Any> {
            host.requireArguments().getString("initial")?.let { put("initial", it) }
            host.requireArguments().getString("hint")?.let { put("hint", it) }
            put("title", host.requireArguments().getString("title").orEmpty())
            put("items", host.items)
            put("selected", host.requireArguments().getInt("selected", -2))
        }

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "save" -> {
                    if (host.requireArguments().getString("initial") == null) return
                    host.selection = call.arguments as? String ?: return
                    host.dismissAllowingStateLoss()
                }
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
