package com.farfarfun.funread.data.entities

import android.os.Parcelable
import kotlinx.parcelize.Parcelize


@Parcelize
data class KeyboardAssist(
    var type: Int = 0,
    var key: String,
    var value: String,
    var serialNo: Int = 0
) : Parcelable
