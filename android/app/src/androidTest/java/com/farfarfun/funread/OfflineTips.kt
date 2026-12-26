package com.farfarfun.funread

import android.view.View
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadTipConfig
import com.farfarfun.funread.ui.book.read.page.PageView
import com.farfarfun.funread.ui.book.read.page.ReadView
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry

internal fun tipsReport(view: ReadView) = buildString {
    val page = PageView(view.context)
    val settings = listOf(
        ReadTipConfig::tipHeaderLeft, ReadTipConfig::tipHeaderMiddle, ReadTipConfig::tipHeaderRight,
        ReadTipConfig::tipFooterLeft, ReadTipConfig::tipFooterMiddle, ReadTipConfig::tipFooterRight,
        ReadTipConfig::headerMode, ReadTipConfig::footerMode
    )
    val original = InstrumentationRegistry.getArguments().getString("phase") != "upgrade"
    fun originalView(id: String): View {
        val res = view.resources.getIdentifier(id, "id", view.context.packageName)
        return checkNotNull(page.findViewById(res))
    }
    val widgets = if (!original) emptyList() else listOf(
        "tv_header_left", "tv_header_middle", "tv_header_right",
        "tv_footer_left", "tv_footer_middle", "tv_footer_right"
    ).map { originalView(it) as TextView }
    val saved = settings.map { it.get() }
    val hidden = ReadBookConfig.hideStatusBar
    try {
        for (hide in listOf(false, true)) {
            ReadBookConfig.hideStatusBar = hide
            for (values in listOf(
                listOf(0, 0, 0, 0, 0, 0, 0, 0),
                listOf(1, 2, 3, 4, 5, 6, 1, 0),
                listOf(7, 8, 9, 10, 11, 0, 2, 1),
                listOf(3, 3, -2, 3, 14, 10, 2, 0),
                listOf(5, 4, 1, 0, 8, 6, -1, 2)
            )) {
                settings.forEachIndexed { i, setting -> setting.set(values[i]) }
                page.upStyle()
                page.upBattery(47)
                page.setProgress(view.curPage.textPage)
                append("$hide $values")
                fun slot(visibility: Int, tag: Any?, battery: Boolean, size: Float, text: String) {
                    append(" | $visibility $tag $battery $size")
                    when (tag) {
                        null, ReadTipConfig.time -> Unit
                        ReadTipConfig.timeBattery, ReadTipConfig.timeBatteryPercentage ->
                            append(" " + text.substringAfterLast(' '))
                        else -> append(" $text")
                    }
                }
                if (original) {
                    for (name in listOf("ll_header", "ll_footer")) append(" " + originalView(name).visibility)
                    for (widget in widgets) {
                        val battery = widget.javaClass.getMethod("isBattery").invoke(widget) as Boolean
                        slot(widget.visibility, widget.tag, battery, widget.textSize, widget.text.toString())
                    }
                } else {
                    val frame = page.tipFrame
                    val layout = page.layout
                    val labels = page.tipLabels()
                    for (i in 6..7) append(" " + if (layout[i] != 0) View.VISIBLE else View.GONE)
                    for (i in 0..5) {
                        val tag = layout[i].takeIf { it > 0 }
                        val battery = frame[4] shr i and 1
                        slot(frame[5 + i * 4], tag, battery != 0, page.textSizes[battery], labels[tag ?: 0])
                    }
                }
                appendLine()
            }
        }
    } finally {
        settings.forEachIndexed { i, setting -> setting.set(saved[i]) }
        ReadBookConfig.hideStatusBar = hidden
    }
}
