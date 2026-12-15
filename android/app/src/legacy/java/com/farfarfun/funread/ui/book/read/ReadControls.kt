package com.farfarfun.funread.ui.book.read

import android.graphics.PorterDuff
import android.view.LayoutInflater
import android.widget.FrameLayout
import android.widget.SeekBar
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.Selector
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.databinding.ViewReadControlsBinding
import com.farfarfun.funread.ui.widget.seekbar.SeekBarChangeListener
import splitties.views.onLongClick

internal class ReadControls(private val menu: ReadMenu, container: FrameLayout) {
    private val binding = ViewReadControlsBinding.inflate(LayoutInflater.from(menu.context), container, true)

    init {
        binding.run {
            seekReadPage.setOnSeekBarChangeListener(object : SeekBarChangeListener {
                override fun onStartTrackingTouch(seekBar: SeekBar) = menu.onReadAction("seekStart")
                override fun onStopTrackingTouch(seekBar: SeekBar) = menu.finishSeek(seekBar.progress)
            })
            fabSearch.setOnClickListener { menu.onReadAction("search") }
            fabAutoPage.setOnClickListener { menu.onReadAction("auto") }
            fabReplaceRule.setOnClickListener { menu.onReadAction("replace") }
            fabNightTheme.setOnClickListener { menu.onReadAction("night") }
            tvPre.setOnClickListener { menu.onReadAction("previous") }
            tvNext.setOnClickListener { menu.onReadAction("next") }
            llCatalog.setOnClickListener { menu.onReadAction("catalog") }
            llReadAloud.setOnClickListener { menu.onReadAction("aloud") }
            llReadAloud.onLongClick { menu.onReadAction("aloudSettings") }
            llFont.setOnClickListener { menu.onReadAction("style") }
            llSetting.setOnClickListener { menu.onReadAction("settings") }
        }
    }

    fun show() = update()

    fun style() = binding.run {
        val bg = menu.menuBgColor
        if (AppConfig.isEInkMode) llBottomBg.setBackgroundResource(R.drawable.bg_eink_border_top)
        else llBottomBg.setBackgroundColor(bg)
        val colors = Selector.colorBuild().setDefaultColor(bg).setPressedColor(ColorUtils.darkenColor(bg)).create()
        fabNightTheme.setImageResource(if (AppConfig.isNightTheme) R.drawable.ic_daytime else R.drawable.ic_brightness)
        listOf(fabSearch, fabAutoPage, fabReplaceRule, fabNightTheme).forEach {
            it.backgroundTintList = colors
            it.setColorFilter(menu.menuTextColor)
        }
        update()
    }

    fun update() = binding.run {
        val text = menu.menuTextColor
        val active = menu.autoPageActive
        fabAutoPage.setImageResource(if (active) R.drawable.ic_auto_page_stop else R.drawable.ic_auto_page)
        fabAutoPage.contentDescription = menu.context.getString(
            if (active) R.string.auto_next_page_stop else R.string.auto_next_page
        )
        fabAutoPage.setColorFilter(text)
        listOf(tvPre, tvNext, tvCatalog, tvReadAloud, tvFont, tvSetting).forEach { it.setTextColor(text) }
        listOf(ivCatalog, ivReadAloud, ivFont, ivSetting).forEach { it.setColorFilter(text, PorterDuff.Mode.SRC_IN) }
        tvPre.isEnabled = menu.previousEnabled
        tvNext.isEnabled = menu.nextEnabled
        seekReadPage.max = menu.seekMax
        seekReadPage.progress = menu.seekPosition
    }
}
