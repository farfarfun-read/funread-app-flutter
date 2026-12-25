package com.farfarfun.funread.ui.main

import androidx.core.view.get
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.view.ThemeBottomNavigationVIew

internal class MainNavigation(private val host: MainActivity, private val bar: ThemeBottomNavigationVIew) {
    private val badge = bar.addBadgeView(0)

    init {
        if (AppConfig.isEInkMode) bar.setBackgroundResource(R.drawable.bg_eink_border_top)
        bar.setOnItemSelectedListener { item ->
            host.selectPage(item.order)
            false
        }
        bar.setOnItemReselectedListener { host.selectPage(it.order) }
    }

    fun update() {
        for (i in 0 until bar.menu.size()) bar.menu[i].isVisible = i in host.pages
        bar.menu[host.selectedPage].isChecked = true
        badge.setBadgeCount(host.pendingBooks)
    }
}
