package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.NativeCore
import kotlin.math.roundToInt

internal object ReaderSliders {
    val style = checkNotNull(NativeCore.sliderLimits("readStyle"))
    val padding = checkNotNull(NativeCore.sliderLimits("padding"))
    val tips = checkNotNull(NativeCore.sliderLimits("tips"))
    val manga = checkNotNull(NativeCore.sliderLimits("mangaFilter"))
    val epaper = checkNotNull(NativeCore.sliderLimits("mangaEpaper"))

    private val edges = listOf(
        ReadBookConfig.Config::headerPaddingTop, ReadBookConfig.Config::headerPaddingBottom,
        ReadBookConfig.Config::headerPaddingLeft, ReadBookConfig.Config::headerPaddingRight,
        ReadBookConfig.Config::paddingTop, ReadBookConfig.Config::paddingBottom,
        ReadBookConfig.Config::paddingLeft, ReadBookConfig.Config::paddingRight,
        ReadBookConfig.Config::footerPaddingTop, ReadBookConfig.Config::footerPaddingBottom,
        ReadBookConfig.Config::footerPaddingLeft, ReadBookConfig.Config::footerPaddingRight
    )
    private val sizes = listOf(
        ReadBookConfig.Config::titleSize, ReadBookConfig.Config::titleTopSpacing, ReadBookConfig.Config::titleBottomSpacing
    )
    private val slots = listOf(
        ReadBookConfig.Config::tipHeaderLeft, ReadBookConfig.Config::tipHeaderMiddle, ReadBookConfig.Config::tipHeaderRight,
        ReadBookConfig.Config::tipFooterLeft, ReadBookConfig.Config::tipFooterMiddle, ReadBookConfig.Config::tipFooterRight
    )

    fun styleValues() = with(ReadBookConfig.config) {
        listOf(textSize - 5, (letterSpacing * 100).roundToInt() + 50, lineSpacingExtra, paragraphSpacing)
    }

    fun setStyle(index: Int, progress: Int) = with(ReadBookConfig.config) {
        require(index in style.indices)
        val value = progress.coerceIn(0, style[index])
        when (index) {
            0 -> textSize = value + 5
            1 -> letterSpacing = (value - 50) / 100f
            2 -> lineSpacingExtra = value
            3 -> paragraphSpacing = value
        }
        Unit
    }

    fun paddingValues() = edges.map { it.get(ReadBookConfig.config) }
    fun titleValues() = sizes.map { it.get(ReadBookConfig.config) }
    fun slotValues() = slots.map { it.get(ReadBookConfig.config) }

    fun setPadding(index: Int, value: Int) {
        require(index in padding.indices)
        edges[index].set(ReadBookConfig.config, value.coerceIn(0, padding[index]))
    }

    fun setTitle(index: Int, value: Int) {
        require(index in tips.indices)
        sizes[index].set(ReadBookConfig.config, value.coerceIn(0, tips[index]))
    }

    fun setSlot(index: Int, value: Int) {
        val updated = requireNotNull(NativeCore.tipSlots(slotValues().toIntArray(), index, value))
        slots.forEachIndexed { i, slot -> slot.set(ReadBookConfig.config, updated[i]) }
    }
}
