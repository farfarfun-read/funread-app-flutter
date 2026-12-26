package com.farfarfun.funread.data.entities.rule

data class FlexChildStyle(
    val layout_flexGrow: Float = 0F,
    val layout_flexShrink: Float = 1F,
    val layout_alignSelf: String = "auto",
    val layout_flexBasisPercent: Float = -1F,
    val layout_wrapBefore: Boolean = false,
) {

    companion object {
        val defaultStyle = FlexChildStyle()
    }

}
