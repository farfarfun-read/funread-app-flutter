package com.farfarfun.funread.ui.book.read

import android.widget.FrameLayout
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

internal class SearchControls(private val menu: SearchMenu, private val container: FrameLayout) {
    private val manager get() = menu.activity?.supportFragmentManager
    private val panel get() = manager?.findFragmentById(container.id) as? Panel

    fun show() {
        val fragments = manager ?: return
        if (panel == null && !fragments.isStateSaved) {
            container.updateLayoutParams { height = 82.dpToPx() }
            fragments.beginTransaction().add(container.id, Panel()).commitNow()
        } else update()
    }

    fun update() {
        if (container.isAttachedToWindow) panel?.refresh(menu.searchInfo)
    }

    class Panel : ReaderPane("readerSearch") {
        private val menu get() = checkNotNull(requireActivity().findViewById<SearchMenu>(R.id.search_menu))
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("main" to R.string.main_menu,
            "previous" to R.string.go_to_top, "next" to R.string.go_to_bottom)

        override fun settings() = with(requireContext()) {
            val bg = bottomBackground
            mapOf("background" to bg, "text" to getPrimaryTextColor(ColorUtils.isColorLight(bg)),
                "info" to menu.searchInfo, "results" to drawableBytes(R.drawable.ic_toc),
                "main" to drawableBytes(R.drawable.ic_menu), "exit" to drawableBytes(R.drawable.ic_auto_page_stop),
                "previous" to drawableBytes(R.drawable.ic_arrow_drop_up),
                "next" to drawableBytes(R.drawable.ic_arrow_drop_down))
        }

        fun refresh(info: String) {
            if (view != null) channel.invokeMethod("info", info)
        }

        override suspend fun handle(call: MethodCall) {
            if (call.method == "height") {
                val height = call.arguments as? Int ?: return
                if (height > 0) menu.findViewById<FrameLayout>(R.id.reader_search_controls)
                    ?.updateLayoutParams { this.height = height.dpToPx() }
            } else menu.onSearchAction(call.method)
        }
    }
}
