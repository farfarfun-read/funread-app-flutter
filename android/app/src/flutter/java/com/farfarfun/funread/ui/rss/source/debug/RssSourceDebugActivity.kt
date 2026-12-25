package com.farfarfun.funread.ui.rss.source.debug

import android.os.Bundle
import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.ui.book.source.debug.SourceDebugActivity
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi

class RssSourceDebugActivity : SourceDebugActivity<RssSourceDebugModel>() {
    override val viewModel by viewModels<RssSourceDebugModel>()
    override val actions = mapOf("list" to R.string.list_src, "content" to R.string.content_src)

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initOutput()
        viewModel.observe(::printLog)
        viewModel.initData(intent.getStringExtra("key")) {
            clearLogs()
            viewModel.rssSource?.let {
                startLoading()
                viewModel.startDebug(it)
            } ?: toastOnUi(R.string.error_no_source)
        }
    }

    override fun action(name: String) {
        when (name) {
            "list" -> showDialogFragment(TextDialog("Html", viewModel.listSrc))
            "content" -> showDialogFragment(TextDialog("Html", viewModel.contentSrc))
        }
    }
}
