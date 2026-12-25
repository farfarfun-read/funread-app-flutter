package com.farfarfun.funread.ui.book.source.debug

import android.os.Bundle
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.help.source.clearExploreKindsCache
import com.farfarfun.funread.help.source.exploreKinds
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

class BookSourceDebugActivity : SourceDebugActivity<BookSourceDebugModel>() {
    override val viewModel by viewModels<BookSourceDebugModel>()
    override val actions = mapOf(
        "search" to R.string.search_src, "book" to R.string.boo_src, "toc" to R.string.toc_src,
        "content" to R.string.content_src, "refresh" to R.string.refresh_explore, "help" to R.string.help
    )
    private val qrCodeResult = registerForActivityResult(QrCodeResult()) { it?.let(::search) }
    private var discovery: Job? = null

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        help = true
        initOutput()
        viewModel.observe(::printLog)
        viewModel.init(intent.getStringExtra("key")) {
            viewModel.bookSource?.ruleSearch?.checkKeyWord?.takeIf { it.isNotBlank() }?.let { keyword = it }
            loadDiscovery()
        }
    }

    private fun loadDiscovery(refresh: Boolean = false) {
        discovery?.cancel()
        discovery = lifecycleScope.launch {
            val source = viewModel.bookSource ?: return@launch
            if (refresh) {
                source.clearExploreKindsCache()
                clearLogs()
                help = true
            }
            choices = emptyList()
            try {
                val kinds = source.exploreKinds().filter { !it.url.isNullOrBlank() }
                val first = kinds.firstOrNull() ?: return@launch
                if (first.title.startsWith("ERROR:")) {
                    printLog(0, "获取发现出错\n${first.url}")
                    help = false
                    return@launch
                }
                choices = kinds.map { listOf(it.title, "${it.title}::${it.url}") }
            } catch (e: NullPointerException) {
                printLog(0, "获取发现出错 JSON 数据错误\n$e")
                help = false
            }
        }
    }

    override fun search(key: String) {
        help = false
        clearLogs()
        viewModel.startDebug(key, { startLoading() }, {
            stopLoading()
            toastOnUi("未获取到书源")
        })
    }

    override fun action(name: String) {
        when (name) {
            "scan" -> qrCodeResult.launch(Unit)
            "search" -> showDialogFragment(TextDialog("html", viewModel.searchSrc))
            "book" -> showDialogFragment(TextDialog("html", viewModel.bookSrc))
            "toc" -> showDialogFragment(TextDialog("html", viewModel.tocSrc))
            "content" -> showDialogFragment(TextDialog("html", viewModel.contentSrc))
            "refresh" -> loadDiscovery(true)
            "help" -> showHelp("debugHelp")
        }
    }
}
