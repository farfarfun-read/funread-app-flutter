package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.windowSize

abstract class ReaderListDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected abstract fun panel(): ReaderPane

    private var height = 56

    override fun onStart() {
        super.onStart()
        resize(height)
    }

    fun resize(dp: Int) {
        height = dp
        val decor = dialog?.window?.decorView ?: return
        val available = requireActivity().windowManager.windowSize.heightPixels
        setLayout(0.9f, (dp.dpToPx() + decor.paddingTop + decor.paddingBottom).coerceAtMost(available))
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, panel()).commitNow()
        }
    }
}
