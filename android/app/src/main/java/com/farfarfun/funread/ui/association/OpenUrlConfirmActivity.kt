package com.farfarfun.funread.ui.association

import android.os.Bundle
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.utils.showDialogFragment

class OpenUrlConfirmActivity :
    BaseActivity() {


    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.fragments.isNotEmpty()) return
        intent.getStringExtra("uri")?.let {
            val mimeType = intent.getStringExtra("mimeType")
            val sourceOrigin = intent.getStringExtra("sourceOrigin")
            val sourceName = intent.getStringExtra("sourceName")
            val sourceType = intent.getIntExtra("sourceType", SourceType.book)
            showDialogFragment(OpenUrlConfirmDialog(it, mimeType, sourceOrigin, sourceName, sourceType))
        } ?: finish()
    }

}
