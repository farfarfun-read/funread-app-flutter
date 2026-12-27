package com.farfarfun.funread.base

import android.content.DialogInterface
import android.os.Bundle
import android.view.WindowManager
import androidx.core.os.bundleOf
import androidx.fragment.app.FragmentActivity
import androidx.fragment.app.FragmentManager
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.filletBackground
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch

internal fun FragmentActivity.chooseOption(title: Int, items: List<String>, select: (Int) -> Unit) {
    lifecycleScope.launch {
        ReaderChoiceDialog.choose(supportFragmentManager, getString(title), items)?.let(select)
    }
}

class ReaderChoiceDialog : ReaderListDialog(fullWidth = true) {
    private val result = CompletableDeferred<Any?>()
    private val items get() = requireNotNull(requireArguments().getStringArrayList("items"))
    private var selection: Any? = null

    companion object {
        suspend fun pick(manager: FragmentManager, call: MethodCall): Any? {
            val choices = call.argument<List<String>>("items")
            val initial = call.argument<String>("initial")
            if ((choices == null) == (initial == null)) return null
            return show(manager, bundleOf(
                "title" to call.argument<String>("title"),
                "items" to ArrayList(choices.orEmpty()),
                "initial" to initial,
                "hint" to call.argument<String>("hint"),
                "selected" to (call.argument<Int>("selected") ?: -2)
            ))
        }

        // Reader preferences occupy only the bottom of the screen, so the wheel needs its own window.
        suspend fun number(manager: FragmentManager, title: String, range: IntRange, value: Int): Int? =
            show(manager, bundleOf("title" to title, "min" to range.first, "max" to range.last,
                "value" to value.coerceIn(range))) as? Int

        suspend fun choose(manager: FragmentManager, title: String, items: List<String>): Int? =
            show(manager, bundleOf("title" to title, "items" to ArrayList(items))) as? Int

        suspend fun edit(
            manager: FragmentManager, title: String, initial: String, hint: String? = null,
            requestKeyboard: Boolean = false, cancel: Boolean = true, message: String? = null
        ): String? = show(manager, bundleOf(
            "title" to title, "initial" to initial, "hint" to hint,
            "message" to message, "requestKeyboard" to requestKeyboard, "cancel" to cancel, "systemButtons" to true
        )) as? String

        private suspend fun show(manager: FragmentManager, args: Bundle): Any? {
            val tag = "readerChoice"
            if (manager.isStateSaved || manager.findFragmentByTag(tag) != null) return null
            val dialog = ReaderChoiceDialog()
            dialog.arguments = args
            dialog.showNow(manager, tag)
            if (args.getBoolean("requestKeyboard")) {
                dialog.dialog?.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
            }
            return dialog.result.await()
        }
    }

    override fun onStart() {
        if (!AppConfig.isEInkMode) dialog?.window?.run {
            setBackgroundDrawable(requireContext().filletBackground)
            decorView.clipToOutline = true
        }
        super.onStart()
        if (requireArguments().containsKey("min")) {
            setLayout(0.9f, 304.dpToPx())
            return
        }
        if (requireArguments().getString("initial") != null) {
            val height = if (requireArguments().getString("message") == null) 150 else 190
            setLayout(0.95f, height.dpToPx())
            return
        }
        val radio = requireArguments().getInt("selected", -2) != -2
        val title = if (requireArguments().getString("title").isNullOrEmpty()) 0 else 54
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
        override val labels: Map<String, Int>
            get() = if (host.requireArguments().getBoolean("systemButtons")) {
                mapOf("ok" to android.R.string.ok, "cancel" to android.R.string.cancel)
            } else emptyMap()

        override fun settings() = buildMap<String, Any> {
            val args = host.requireArguments()
            if (args.containsKey("min")) {
                put("title", args.getString("title").orEmpty())
                for (key in listOf("min", "max", "value")) put(key, args.getInt(key))
                put("background", requireContext().getColor(R.color.background_card))
                return@buildMap
            }
            host.requireArguments().getString("initial")?.let { put("initial", it) }
            host.requireArguments().getString("hint")?.let { put("hint", it) }
            host.requireArguments().getString("message")?.let { put("message", it) }
            put("title", host.requireArguments().getString("title").orEmpty())
            if (host.requireArguments().getString("initial") == null) put("items", host.items)
            put("cancel", host.requireArguments().getBoolean("cancel", true))
            put("selected", host.requireArguments().getInt("selected", -2))
        }

        override suspend fun handle(call: MethodCall) {
            val args = host.requireArguments()
            if (args.containsKey("min")) {
                if (call.method == "pick") {
                    val value = call.arguments as? Int ?: return
                    if (value !in args.getInt("min")..args.getInt("max")) return
                    host.selection = value
                } else if (call.method != "cancel") return
                host.dismissAllowingStateLoss()
                return
            }
            when (call.method) {
                "save" -> {
                    if (host.requireArguments().getString("initial") == null) return
                    host.selection = call.arguments as? String ?: return
                    host.dismissAllowingStateLoss()
                }
                "pick" -> {
                    if (host.requireArguments().getString("initial") != null) return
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
