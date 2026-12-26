package com.farfarfun.funread.ui.book.toc

import android.content.Intent
import android.os.Bundle
import androidx.activity.viewModels
import androidx.viewbinding.ViewBinding
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.widget.dialog.WaitDialog

abstract class TocHost<VB : ViewBinding> : VMBaseActivity<VB, TocViewModel>(), TxtTocRuleDialog.CallBack {
    override val viewModel by viewModels<TocViewModel>()
    private val waitDialog = lazy { WaitDialog(this) }
    private val exportDir = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            when (it.requestCode) {
                1 -> viewModel.saveBookmark(uri)
                2 -> viewModel.saveBookmarkMd(uri)
            }
        }
    }

    fun export(markdown: Boolean) = exportDir.launch { requestCode = if (markdown) 2 else 1 }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        viewModel.loading.observe(this) {
            if (it) waitDialog.value.show() else if (waitDialog.isInitialized()) waitDialog.value.dismiss()
        }
        viewModel.reversedIndex.observe(this) {
            setResult(RESULT_OK, Intent().putExtra("index", it).putExtra("chapterPos", 0))
        }
        intent.getStringExtra("bookUrl")?.let { viewModel.initBook(it) }
    }

    override fun onDestroy() {
        if (waitDialog.isInitialized()) waitDialog.value.dismiss()
        super.onDestroy()
    }

    override fun onTocRegexDialogResult(tocRegex: String) {
        viewModel.changeRule(regex = tocRegex)
    }
}
