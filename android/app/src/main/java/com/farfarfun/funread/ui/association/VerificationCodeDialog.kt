package com.farfarfun.funread.ui.association

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.api.SourceVerification
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.ui.widget.dialog.PhotoDialog
import com.farfarfun.funread.utils.showDialogFragment

class VerificationCodeDialog() : VerificationPrompt() {

    constructor(
        imageUrl: String,
        sourceOrigin: String? = null,
        sourceName: String? = null,
        sourceType: Int
    ) : this() {
        arguments = Bundle().apply {
            putString("imageUrl", imageUrl)
            putString("sourceOrigin", sourceOrigin)
            putString("sourceName", sourceName)
            putInt("sourceType", sourceType)
        }
    }

    private val requestId get() = activity?.intent?.getStringExtra("verificationId")

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?): Unit = binding.run {
        val arguments = arguments ?: return@run
        val sourceOrigin = arguments.getString("sourceOrigin")
        val imageUrl = arguments.getString("imageUrl") ?: return@run
        ImageProvider.remove(imageUrl)
        showPrompt(imageUrl, sourceOrigin) { showDialogFragment(PhotoDialog(imageUrl, sourceOrigin)) }
    }

    override fun submit(code: String) {
        if (dialog?.isShowing != true) return
        SourceVerification.answer(requestId, code)
        dismiss()
    }


    override fun onDestroy() {
        if (activity?.isChangingConfigurations != true) SourceVerification.answer(requestId, "")
        super.onDestroy()
        activity?.takeUnless { it.isChangingConfigurations }?.finish()
    }

}
