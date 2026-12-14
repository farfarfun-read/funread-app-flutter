package com.farfarfun.funread.ui.login

import android.view.View
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.rule.RowUi
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

class LoginFields : ReaderPane("sourceLogin") {
    companion object {
        fun attach(dialog: SourceLoginDialog): LoginFields {
            dialog.binding.loginScroll.visibility = View.GONE
            dialog.binding.loginFields.apply {
                updateLayoutParams { height = 80.dpToPx() }
                visibility = View.VISIBLE
            }
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(R.id.login_fields) as? LoginFields ?: LoginFields().also {
                manager.beginTransaction().add(R.id.login_fields, it).commitNow()
            }
        }
    }

    private val host get() = requireParentFragment() as SourceLoginDialog
    override fun getTransparencyMode() = TransparencyMode.transparent
    override fun shouldAttachEngineToActivity() = false
    override val labels = emptyMap<String, Int>()

    override fun settings(): Map<String, Any> {
        val saved = host.source?.getLoginInfoMap()
        val context = requireContext()
        return mapOf("background" to context.getCompatColor(R.color.background_card),
            "button" to context.getCompatColor(R.color.btn_bg_press),
            "pressed" to context.getCompatColor(R.color.btn_bg_press_2),
            "rows" to host.rows.mapIndexed { index, row ->
            val style = row.style()
            val input = row.type == RowUi.Type.text || row.type == RowUi.Type.password
            mapOf("index" to index, "type" to row.type, "title" to row.name,
                "value" to if (input) saved?.get(row.name).orEmpty() else null,
                "basis" to style.layout_flexBasisPercent, "grow" to style.layout_flexGrow,
                "wrap" to style.layout_wrapBefore)
        })
    }

    fun submit() {
        channel.invokeMethod("submit", null)
    }

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "height" -> {
                val dp = call.arguments as? Int ?: return
                if (dp > 0) host.binding.run {
                    val available = root.height - root.paddingTop - root.paddingBottom - toolBar.height
                    loginFields.updateLayoutParams { height = dp.dpToPx().coerceAtMost(available.coerceAtLeast(1)) }
                }
            }
            "submit", "button" -> {
                val values = call.argument<List<*>>("values") ?: return
                val index = if (call.method == "button") call.argument<Int>("index") ?: return else null
                host.applyFields(index, values)
            }
        }
    }
}
