package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.setLayout
import io.flutter.embedding.android.TransparencyMode

abstract class ReaderFormDialog : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    protected abstract fun panel(): Editor

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (arguments == null) {
            dismiss()
        } else if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, panel()).commitNow()
        }
    }

    abstract class Editor(page: String) : ReaderPane(page) {
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
    }
}
