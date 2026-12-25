package com.farfarfun.funread.ui.book.read.config

import androidx.fragment.app.FragmentActivity
import com.jaredrummler.android.colorpicker.ColorPickerDialog

typealias ReaderColorListener = com.jaredrummler.android.colorpicker.ColorPickerDialogListener

internal fun FragmentActivity.chooseReaderColor(id: Int, color: Int) {
    ColorPickerDialog.newBuilder().setColor(color).setShowAlphaSlider(false)
        .setDialogType(ColorPickerDialog.TYPE_CUSTOM).setDialogId(id).show(this)
}
