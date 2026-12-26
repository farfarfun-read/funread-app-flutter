package com.farfarfun.funread.ui.rss.article

import com.farfarfun.funread.databinding.ActivityRssArtivlesBinding
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.utils.gone

internal const val flutterRssHeader = false

internal class RssHeader(host: RssSortActivity, private val binding: ActivityRssArtivlesBinding) {
    init {
        binding.tabLayout.setupWithViewPager(binding.viewPager)
        binding.tabLayout.setSelectedTabIndicatorColor(host.accentColor)
    }

    fun update(title: String?, tabs: List<Pair<String, String>>) {
        binding.titleBar.title = title
        binding.tabLayout.gone(tabs.size <= 1)
    }

    fun showMenu() = Unit
}
