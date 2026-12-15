package com.farfarfun.funread

import android.view.View
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadTipConfig
import com.farfarfun.funread.ui.book.read.page.PageView
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.widget.BatteryView

internal fun tipsReport(view: ReadView) = buildString {
    val page = PageView(view.context)
    val settings = listOf(
        ReadTipConfig::tipHeaderLeft, ReadTipConfig::tipHeaderMiddle, ReadTipConfig::tipHeaderRight,
        ReadTipConfig::tipFooterLeft, ReadTipConfig::tipFooterMiddle, ReadTipConfig::tipFooterRight,
        ReadTipConfig::headerMode, ReadTipConfig::footerMode
    )
    val slots = listOf(
        R.id.tv_header_left, R.id.tv_header_middle, R.id.tv_header_right,
        R.id.tv_footer_left, R.id.tv_footer_middle, R.id.tv_footer_right
    ).map { checkNotNull(page.findViewById<BatteryView>(it)) }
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
                for (id in listOf(R.id.ll_header, R.id.ll_footer)) {
                    append(" ${checkNotNull(page.findViewById<View>(id)).visibility}")
                }
                for (slot in slots) {
                    append(" | ${slot.visibility} ${slot.tag} ${slot.isBattery} ${slot.textSize}")
                    when (slot.tag) {
                        null, ReadTipConfig.time -> Unit
                        ReadTipConfig.timeBattery, ReadTipConfig.timeBatteryPercentage ->
                            append(" " + slot.text.toString().substringAfterLast(' '))
                        else -> append(" ${slot.text}")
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
