package com.farfarfun.funread.ui.book.read

import android.view.LayoutInflater
import android.widget.FrameLayout
import com.farfarfun.funread.databinding.ViewSearchControlsBinding
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.utils.ColorUtils

internal class SearchControls(private val menu: SearchMenu, container: FrameLayout) {
    private val binding = ViewSearchControlsBinding.inflate(LayoutInflater.from(menu.context), container, true)

    init {
        binding.run {
            val bg = menu.context.bottomBackground
            val text = menu.context.getPrimaryTextColor(ColorUtils.isColorLight(bg))
            llSearchBaseInfo.setBackgroundColor(bg)
            llBottomBg.setBackgroundColor(bg)
            listOf(tvMainMenu, tvSearchResults, tvSearchExit, tvCurrentSearchInfo).forEach { it.setTextColor(text) }
            listOf(ivMainMenu, ivSearchResults, ivSearchExit, ivSearchContentUp, ivSearchContentDown)
                .forEach { it.setColorFilter(text) }
            llSearchResults.setOnClickListener { menu.onSearchAction("results") }
            llMainMenu.setOnClickListener { menu.onSearchAction("main") }
            llSearchExit.setOnClickListener { menu.onSearchAction("exit") }
            ivSearchContentUp.setOnClickListener { menu.onSearchAction("previous") }
            ivSearchContentDown.setOnClickListener { menu.onSearchAction("next") }
        }
    }

    fun show() = update()

    fun update() {
        binding.tvCurrentSearchInfo.text = menu.searchInfo
    }
}
