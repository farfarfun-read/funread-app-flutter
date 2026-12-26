package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadTipConfig
import com.farfarfun.funread.model.NativeCore
import kotlin.math.roundToInt

internal object ReaderSliders {
    val style = checkNotNull(NativeCore.sliderLimits("readStyle"))
    val padding = checkNotNull(NativeCore.sliderLimits("padding"))
    val tips = checkNotNull(NativeCore.sliderLimits("tips"))
    val manga = checkNotNull(NativeCore.sliderLimits("mangaFilter"))
    val epaper = checkNotNull(NativeCore.sliderLimits("mangaEpaper"))

    private val edges = listOf(
        ReadBookConfig::headerPaddingTop, ReadBookConfig::headerPaddingBottom,
        ReadBookConfig::headerPaddingLeft, ReadBookConfig::headerPaddingRight,
        ReadBookConfig::paddingTop, ReadBookConfig::paddingBottom,
        ReadBookConfig::paddingLeft, ReadBookConfig::paddingRight,
        ReadBookConfig::footerPaddingTop, ReadBookConfig::footerPaddingBottom,
        ReadBookConfig::footerPaddingLeft, ReadBookConfig::footerPaddingRight
    )
    private val sizes = listOf(
        ReadBookConfig::titleSize, ReadBookConfig::titleTopSpacing, ReadBookConfig::titleBottomSpacing
    )
    private val slots = listOf(
        ReadTipConfig::tipHeaderLeft, ReadTipConfig::tipHeaderMiddle, ReadTipConfig::tipHeaderRight,
        ReadTipConfig::tipFooterLeft, ReadTipConfig::tipFooterMiddle, ReadTipConfig::tipFooterRight
    )

    fun styleValues() = with(ReadBookConfig) {
        listOf(textSize - 5, (letterSpacing * 100).roundToInt() + 50, lineSpacingExtra, paragraphSpacing)
    }

    fun setStyle(index: Int, progress: Int) = with(ReadBookConfig) {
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

    fun paddingValues() = edges.map { it.get() }
    fun titleValues() = sizes.map { it.get() }
    fun slotValues() = slots.map { it.get() }

    fun setPadding(index: Int, value: Int) {
        require(index in padding.indices)
        edges[index].set(value.coerceIn(0, padding[index]))
    }

    fun setTitle(index: Int, value: Int) {
        require(index in tips.indices)
        sizes[index].set(value.coerceIn(0, tips[index]))
    }

    fun setSlot(index: Int, choice: Int) {
        val value = requireNotNull(ReadTipConfig.tipValues.getOrNull(choice))
        val updated = requireNotNull(NativeCore.tipSlots(slotValues().toIntArray(), index, value))
        slots.forEachIndexed { i, slot -> slot.set(updated[i]) }
    }
}
