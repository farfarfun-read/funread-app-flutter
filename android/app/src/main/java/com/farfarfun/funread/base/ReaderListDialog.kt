package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.windowSize

abstract class ReaderListDialog(
    private val fullWidth: Boolean = false,
    private var height: Int = 56,
    private val widthFraction: Float = 0.9f
) : BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected abstract fun panel(): ReaderPane

    override fun onStart() {
        super.onStart()
        resize(height)
    }

    fun resize(dp: Int) {
        height = dp
        val decor = dialog?.window?.decorView ?: return
        val available = requireActivity().windowManager.windowSize.heightPixels
        val pixels = (dp.dpToPx() + decor.paddingTop + decor.paddingBottom).coerceAtMost(available)
        if (fullWidth) setLayout(ViewGroup.LayoutParams.MATCH_PARENT, pixels)
        else setLayout(widthFraction, pixels)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, panel()).commitNow()
        }
    }
}
