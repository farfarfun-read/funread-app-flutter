package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import android.os.Bundle
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.utils.showDialogFragment

/**
 * 验证码
 */
class VerificationCodeActivity :
    BaseActivity(layoutId = R.layout.activity_translucence) {


    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.fragments.isNotEmpty()) return
        intent.getStringExtra("imageUrl")?.let {
            val sourceOrigin = intent.getStringExtra("sourceOrigin")
            val sourceName = intent.getStringExtra("sourceName")
            val sourceType = intent.getIntExtra("sourceType", SourceType.book)
            showDialogFragment(
                VerificationCodeDialog(it, sourceOrigin, sourceName, sourceType)
            )
        } ?: finish()
    }

}