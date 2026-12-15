package com.farfarfun.funread.ui.book.read

import android.view.LayoutInflater
import android.widget.FrameLayout
import android.widget.SeekBar
import com.farfarfun.funread.databinding.ViewMangaControlsBinding
import com.farfarfun.funread.ui.widget.seekbar.SeekBarChangeListener

internal class MangaControls(private val menu: MangaMenu, container: FrameLayout) {
    private val binding = ViewMangaControlsBinding.inflate(LayoutInflater.from(menu.context), container, true)

    init {
        binding.tvNext.setOnClickListener { menu.onReadAction("next") }
        binding.tvPre.setOnClickListener { menu.onReadAction("previous") }
        binding.seekReadPage.setOnSeekBarChangeListener(object : SeekBarChangeListener {
            override fun onProgressChanged(seekBar: SeekBar, progress: Int, fromUser: Boolean) {
                if (fromUser) menu.onReadAction("seekTo", progress)
            }

            override fun onStartTrackingTouch(seekBar: SeekBar) = menu.onReadAction("seekStart")
            override fun onStopTrackingTouch(seekBar: SeekBar) = menu.onReadAction("seek")
        })
    }

    fun show() = update()

    fun update() {
        binding.seekReadPage.max = menu.seekMax
        binding.seekReadPage.progress = menu.seekPosition
    }
}
