package com.farfarfun.funread.ui.widget.number

import android.content.Context
import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.findFragmentActivity
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall

class NumberPickerDialog(context: Context) {
    private val activity = requireNotNull(findFragmentActivity(context))
    private var title = ""
    private var min = 0
    private var max = 0
    private var value = 0
    private var neutral: String? = null
    private var reset: (() -> Unit)? = null

    fun setTitle(title: String) = apply { this.title = title }
    fun setMinValue(value: Int) = apply { min = value }
    fun setMaxValue(value: Int) = apply { max = value }
    fun setValue(value: Int) = apply { this.value = value }
    fun setCustomButton(textId: Int, listener: (() -> Unit)?) = apply {
        neutral = activity.getString(textId)
        reset = listener
    }

    fun show(callBack: (Int) -> Unit) {
        val picker = Picker()
        picker.arguments = bundleOf(
            "min" to min, "max" to max, "value" to value.coerceIn(min, max),
            "title" to title, "neutral" to neutral
        )
        picker.confirm = callBack
        picker.reset = reset
        picker.show(activity.supportFragmentManager, "numberPicker")
    }

    class Picker : ReaderListDialog(height = 304) {
        internal var confirm: ((Int) -> Unit)? = null
        internal var reset: (() -> Unit)? = null
        override fun panel() = Panel()

        override fun onStart() {
            super.onStart()
            if (confirm == null) dismissAllowingStateLoss()
        }
    }

    class Panel : ReaderPane("numberPicker") {
        private val host get() = requireParentFragment() as Picker
        private val args get() = host.requireArguments()
        override val labels = emptyMap<String, Int>()
        override fun settings() = mapOf(
            "min" to args.getInt("min"), "max" to args.getInt("max"), "value" to args.getInt("value"),
            "title" to args.getString("title").orEmpty(), "neutral" to args.getString("neutral").orEmpty(),
            "background" to requireContext().getCompatColor(R.color.background_card)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val confirm = host.confirm ?: return null
            if (host.dialog?.isShowing != true) return null
            val value = call.arguments as? Int
            when (call.method) {
                "ok" -> require(value != null && value in args.getInt("min")..args.getInt("max"))
                "cancel", "reset" -> Unit
                else -> return null
            }
            host.confirm = null
            host.dismissAllowingStateLoss()
            if (call.method == "ok") confirm(requireNotNull(value))
            if (call.method == "reset") host.reset?.invoke()
            return null
        }
    }
}
