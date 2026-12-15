package com.farfarfun.funread.ui.book.read

import android.graphics.PorterDuff
import android.view.LayoutInflater
import android.widget.FrameLayout
import android.widget.SeekBar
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

    fun update() = binding.run {
        val text = menu.menuTextColor
        listOf(tvPre, tvNext, tvCatalog, tvReadAloud, tvFont, tvSetting).forEach { it.setTextColor(text) }
        listOf(ivCatalog, ivReadAloud, ivFont, ivSetting).forEach { it.setColorFilter(text, PorterDuff.Mode.SRC_IN) }
        tvPre.isEnabled = menu.previousEnabled
        tvNext.isEnabled = menu.nextEnabled
        seekReadPage.max = menu.seekMax
        seekReadPage.progress = menu.seekPosition
    }
}
