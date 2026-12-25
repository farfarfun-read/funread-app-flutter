package com.farfarfun.funread.ui.book.changesource

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.Lifecycle.State.STARTED
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.api.enabledSourceGroups
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.book.source.manage.BookSourceActivity
import com.farfarfun.funread.utils.StartActivityContract
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.startActivity
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

abstract class SourceDialog(val chapterMode: Boolean) : BaseDialogFragment(sourceLayout(chapterMode)) {
    abstract val viewModel: ChangeBookSourceViewModel
    abstract fun selectSource(searchBook: SearchBook)
    protected val callBack: ChangeBookSourceDialog.CallBack? get() = activity as? ChangeBookSourceDialog.CallBack
    val oldBookUrl get() = callBack?.oldBook?.bookUrl
    val results: ChangeSourceAdapter by lazy { ChangeSourceAdapter(this) }
    val heading get() = (viewModel as? ChangeChapterSourceViewModel)?.chapterTitle ?: viewModel.name
    var groups: List<String> = emptyList()
        private set
    var progress: String = ""
        private set
    val searching get() = viewModel.searchStateData.value == true

    private val editSourceResult =
        registerForActivityResult(StartActivityContract(BookSourceEditActivity::class.java)) {
            if (chapterMode) viewModel.startSearch()
            else it.data?.getStringExtra("origin")?.let { origin -> viewModel.startSearch(origin) }
        }

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        viewModel.initData(arguments, callBack?.oldBook, activity is ReadBookActivity)
        progress = callBack?.oldBook?.originName.orEmpty()
        results.attach(view)
        val owner = viewLifecycleOwner
        viewModel.searchStateData.observe(owner) { results.updatePanel() }
        owner.lifecycleScope.launch {
            owner.lifecycle.currentStateFlow.first { it.isAtLeast(STARTED) }
            viewModel.searchDataFlow.conflate().collect {
                results.setItems(it)
                delay(1000)
            }
        }
        if (!chapterMode) owner.lifecycleScope.launch {
            owner.repeatOnLifecycle(STARTED) {
                viewModel.changeSourceProgress.drop(1).collect { (count, name) ->
                    progress = getString(R.string.change_source_progress, results.itemCount,
                        count, viewModel.totalSourceCount, name)
                    results.updatePanel()
                    delay(500)
                }
            }
        }
        owner.lifecycleScope.launch {
            enabledSourceGroups().conflate().collect {
                groups = it.distinct()
                results.updatePanel()
            }
        }
        viewModel.searchFinishCallback = { empty ->
            val group = AppConfig.searchGroup
            if (empty && group.isNotEmpty()) owner.lifecycleScope.launch {
                if (group != AppConfig.searchGroup) return@launch
                confirm(R.string.empty_source_group, getString(R.string.search_all_sources, group), chapterMode) {
                    if (group == AppConfig.searchGroup) {
                        AppConfig.searchGroup = ""
                        results.updatePanel()
                        viewModel.startSearch()
                    }
                }
            }
        }
    }

    internal val requests = SourceRequests()
    private var prompt: android.app.Dialog? = null

    internal fun confirm(title: Int, message: String, yesNo: Boolean, accept: () -> Unit) {
        prompt?.dismiss()
        prompt = requireActivity().readerConfirmation(title, message,
            if (yesNo) R.string.yes else android.R.string.ok,
            if (yesNo) R.string.no else android.R.string.cancel
        ) { if (it == true && view != null) accept() }
    }

    override fun onDestroyView() {
        requests.cancel()
        prompt?.dismiss()
        prompt = null
        viewModel.searchFinishCallback = null
        super.onDestroyView()
    }

    fun command(key: String, value: String = "") {
        when (key) {
            "close" -> return dismissAllowingStateLoss()
            "screen" -> return viewModel.screen(value)
            "startStop" -> return viewModel.startOrStopSearch()
            "manage" -> startActivity<BookSourceActivity>()
            "refreshList" -> viewModel.startRefreshList()
            "checkAuthor" -> {
                AppConfig.changeSourceCheckAuthor = !AppConfig.changeSourceCheckAuthor
                viewLifecycleOwner.lifecycleScope.launch(IO) { viewModel.refresh() }
            }
            "loadInfo" -> AppConfig.changeSourceLoadInfo = !AppConfig.changeSourceLoadInfo
            "loadToc" -> AppConfig.changeSourceLoadToc = !AppConfig.changeSourceLoadToc
            "loadWords" -> {
                AppConfig.changeSourceLoadWordCount = !AppConfig.changeSourceLoadWordCount
                viewModel.onLoadWordCountChecked(AppConfig.changeSourceLoadWordCount)
                results.refreshCurrent()
            }
            "group" -> {
                if (value == AppConfig.searchGroup || (value.isNotEmpty() && value !in groups)) return
                AppConfig.searchGroup = value
                viewLifecycleOwner.lifecycleScope.launch(IO) {
                    viewModel.stopSearch()
                    if (viewModel.refresh()) viewModel.startSearch()
                }
            }
            else -> error("Unknown source command")
        }
        results.updatePanel()
    }

    fun topSource(searchBook: SearchBook) {
        viewModel.topSource(searchBook)
    }

    fun bottomSource(searchBook: SearchBook) {
        viewModel.bottomSource(searchBook)
    }

    fun editSource(searchBook: SearchBook) {
        editSourceResult.launch {
            putExtra("sourceUrl", searchBook.origin)
        }
    }

    fun disableSource(searchBook: SearchBook) {
        viewModel.disableSource(searchBook)
    }

    fun deleteSource(searchBook: SearchBook) {
        viewModel.del(searchBook)
        if (oldBookUrl == searchBook.bookUrl) {
            val type = callBack?.oldBook?.type
            requests.start(viewLifecycleOwner.lifecycleScope, { viewModel.fallback(type) }) { result ->
                if (oldBookUrl != searchBook.bookUrl) return@start
                result.onSuccess { callBack?.changeTo(it.source, it.book, it.chapters) }
                    .onFailure { toastOnUi("自动换源失败\n${it.localizedMessage}") }
            }
        }
    }

    fun setBookScore(searchBook: SearchBook, score: Int) {
        viewModel.setBookScore(searchBook, score)
    }

    fun getBookScore(searchBook: SearchBook): Int {
        return viewModel.getBookScore(searchBook)
    }

    override fun observeLiveBus() {
        observeEvent<String>(EventBus.SOURCE_CHANGED) {
            results.refreshCurrent()
        }
    }

}
