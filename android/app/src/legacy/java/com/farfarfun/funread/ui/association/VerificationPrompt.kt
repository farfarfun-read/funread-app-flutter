package com.farfarfun.funread.ui.association

import android.graphics.Bitmap
import com.bumptech.glide.RequestBuilder
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogVerificationCodeViewBinding
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

abstract class VerificationPrompt : SourcePrompt(R.layout.dialog_verification_code_view) {
    val binding by viewBinding(DialogVerificationCodeViewBinding::bind)
    protected abstract fun submit(code: String)

    protected fun showPrompt(request: RequestBuilder<Bitmap>, preview: () -> Unit) {
        initMenu(binding.toolBar, R.menu.verification_code) { confirmInput() }
        request.into(binding.verificationCodeImageView)
        binding.verificationCodeImageView.setOnClickListener { preview() }
    }

    protected fun confirmInput() = submit(binding.verificationCode.text.toString())
}
