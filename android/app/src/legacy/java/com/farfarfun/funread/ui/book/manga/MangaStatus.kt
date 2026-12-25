package com.farfarfun.funread.ui.book.manga

import androidx.core.view.isVisible
import com.farfarfun.funread.databinding.ActivityMangaBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig

internal class MangaStatus(private val binding: ActivityMangaBinding) {
    companion object {
        fun attach(host: ReadMangaActivity, binding: ActivityMangaBinding) = MangaStatus(binding)
    }

    val loading get() = binding.flLoading.isVisible

    init {
        binding.pbLoading.isVisible = !AppConfig.isEInkMode
        binding.tvRetry.setOnClickListener {
            showLoading()
            ReadManga.loadOrUpContent()
        }
    }

    fun showLoading() {
        binding.flLoading.isVisible = true
        binding.llLoading.isVisible = true
        binding.llRetry.isVisible = false
    }

    fun failed(message: String, retry: Boolean) {
        binding.llLoading.isVisible = false
        binding.llRetry.isVisible = true
        binding.tvRetry.isVisible = retry
        binding.tvMsg.text = message
    }

    fun loaded() {
        binding.flLoading.isVisible = false
    }

    fun footer(config: MangaFooterConfig, label: String) {
        binding.infobar.isVisible = !config.hideFooter
        binding.infobar.textInfoAlignment = config.footerOrientation
        binding.infobar.update(label)
    }
}
