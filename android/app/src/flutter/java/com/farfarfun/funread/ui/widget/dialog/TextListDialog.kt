package com.farfarfun.funread.ui.widget.dialog

import androidx.core.os.bundleOf
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.ui.about.LogPanel
import com.farfarfun.funread.utils.setLayout

class TextListDialog() : ReaderListDialog() {
    constructor(title: String, values: ArrayList<String>) : this() {
        arguments = bundleOf("title" to title, "values" to values)
    }

    override fun panel() = LogPanel()

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }
}
