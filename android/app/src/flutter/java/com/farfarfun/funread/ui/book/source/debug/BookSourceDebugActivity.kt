package com.farfarfun.funread.ui.book.source.debug

import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import androidx.activity.viewModels
import androidx.appcompat.widget.SearchView
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.help.source.clearExploreKindsCache
import com.farfarfun.funread.help.source.exploreKinds
import com.farfarfun.funread.lib.dialogs.selector
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.launch

class BookSourceDebugActivity : SourceDebugActivity<BookSourceDebugModel>() {

    override val viewModel by viewModels<BookSourceDebugModel>()

    private val searchView: SearchView by lazy {
        binding.titleBar.findViewById(R.id.search_view)
    }
    private val qrCodeResult = registerForActivityResult(QrCodeResult()) {
        it?.let {
            startSearch(it)
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initOutput()
        initSearchView()
        viewModel.init(intent.getStringExtra("key")) {
            initHelpView()
        }
        viewModel.observe(::printLog)
    }

    private fun initSearchView() {
        searchView.onActionViewExpanded()
        searchView.isSubmitButtonEnabled = true
        searchView.queryHint = getString(R.string.search_book_key)
        searchView.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
            override fun onQueryTextSubmit(query: String?): Boolean {
                searchView.clearFocus()
                help = false
                startSearch(query ?: "我的")
                return true
            }

            override fun onQueryTextChange(newText: String?): Boolean {
                return false
            }
        })
        searchView.setOnQueryTextFocusChangeListener { _, hasFocus ->
            help = hasFocus
        }
        help = true
    }

    private var selectExplore: (() -> Unit)? = null

    private fun initHelpView() {
        viewModel.bookSource?.ruleSearch?.checkKeyWord?.takeIf { it.isNotBlank() }?.let { keyword = it }
        initExploreKinds()
    }

    override fun shortcut(name: String) {
        if (viewModel.bookSource == null) return
        when (name) {
            "keyword" -> searchView.setQuery(keyword, true)
            "system" -> searchView.setQuery("系统", true)
            "explore" -> if (!explore.startsWith("ERROR:")) searchView.setQuery(explore, true)
            "choose" -> selectExplore?.invoke()
            "info" -> if (searchView.query.isNotBlank()) searchView.setQuery(searchView.query, true)
            "toc" -> prefixAutoComplete("++")
            "content" -> prefixAutoComplete("--")
        }
    }

    private fun initExploreKinds() {
        lifecycleScope.launch {
            try {
                val exploreKinds = viewModel.bookSource?.exploreKinds()?.filter {
                    !it.url.isNullOrBlank()
                }
                exploreKinds?.firstOrNull()?.let {
                    explore = "${it.title}::${it.url}"
                    if (it.title.startsWith("ERROR:")) {
                        printLog(0, "获取发现出错\n${it.url}")
                        help = false
                        searchView.clearFocus()
                        return@launch
                    }
                }
                @Suppress("USELESS_ELVIS")
                exploreKinds?.map { it.title ?: "" }?.let { exploreKindTitles ->
                    selectExplore = {
                        selector("选择发现", exploreKindTitles) { _, index ->
                            val item = exploreKinds[index]
                            explore = "${item.title}::${item.url}"
                            searchView.setQuery(explore, true)
                        }
                    }
                }
            } catch (e: NullPointerException) {
                printLog(0, "获取发现出错 JSON 数据错误\n$e")
                help = false
                searchView.clearFocus()
            }
        }
    }

    private fun prefixAutoComplete(prefix: String) {
        val query = searchView.query
        if (query.isNullOrBlank() || query.length <= 2) {
            searchView.setQuery(prefix, false)
        } else {
            if (!query.startsWith(prefix)) {
                searchView.setQuery("$prefix$query", true)
            } else {
                searchView.setQuery(query, true)
            }
        }
    }

    private fun startSearch(key: String) {
        clearLogs()
        viewModel.startDebug(key, {
            startLoading()
        }, {
            toastOnUi("未获取到书源")
        })
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.book_source_debug, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_scan -> qrCodeResult.launch()
            R.id.menu_search_src -> showDialogFragment(TextDialog("html", viewModel.searchSrc))
            R.id.menu_book_src -> showDialogFragment(TextDialog("html", viewModel.bookSrc))
            R.id.menu_toc_src -> showDialogFragment(TextDialog("html", viewModel.tocSrc))
            R.id.menu_content_src -> showDialogFragment(TextDialog("html", viewModel.contentSrc))
            R.id.menu_refresh_explore -> lifecycleScope.launch {
                viewModel.bookSource?.clearExploreKindsCache()
                clearLogs()
                help = true
                initExploreKinds()
            }

            R.id.menu_help -> showHelp("debugHelp")
        }
        return super.onCompatOptionsItemSelected(item)
    }

}
