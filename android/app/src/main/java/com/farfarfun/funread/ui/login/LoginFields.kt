package com.farfarfun.funread.ui.login

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.rule.RowUi
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

class LoginFields : ReaderPane("sourceLogin") {
    companion object {
        fun attach(dialog: SourceLoginDialog): LoginFields {
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(R.id.login_fields) as? LoginFields ?: LoginFields().also {
                manager.beginTransaction().add(R.id.login_fields, it).commitNow()
            }
        }
    }

    private val host get() = requireParentFragment() as SourceLoginDialog
    override fun getTransparencyMode() = TransparencyMode.transparent
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf(
        "more" to R.string.more_menu, "header" to R.string.show_login_header,
        "remove" to R.string.del_login_header, "log" to R.string.log
    )

    override fun settings(): Map<String, Any> {
        val saved = host.source?.getLoginInfoMap()
        val context = requireContext()
        return mapOf(
            "title" to getString(R.string.login_source, host.source?.getTag()),
            "check" to context.drawableBytes(R.drawable.ic_check),
            "background" to context.getCompatColor(R.color.background_card),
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

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "header", "remove", "log" -> host.menu(call.method)
            "submit", "button" -> {
                val values = call.argument<List<*>>("values") ?: return
                val index = if (call.method == "button") call.argument<Int>("index") ?: return else null
                host.applyFields(index, values)
            }
        }
    }
}
