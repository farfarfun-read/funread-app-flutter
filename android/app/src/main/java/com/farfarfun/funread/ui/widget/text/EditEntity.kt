package com.farfarfun.funread.ui.widget.text

import com.farfarfun.funread.appCtx

data class EditEntity(
    var key: String,
    var value: String?,
    var hint: String,
    val viewType: Int = 0
) {

    constructor(
        key: String,
        value: String?,
        hint: Int,
        viewType: Int = 0
    ) : this(
        key,
        value,
        appCtx.getString(hint),
        viewType
    )

    @Suppress("unused")
    object ViewType {

        const val checkBox = 1

    }

}