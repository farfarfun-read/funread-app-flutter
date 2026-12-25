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
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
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

abstract class SourceDialog(layout: Int) : BaseDialogFragment(layout) {
    abstract val viewModel: ChangeBookSourceViewModel
    abstract fun selectSource(searchBook: SearchBook)
    protected val callBack: ChangeBookSourceDialog.CallBack? get() = activity as? ChangeBookSourceDialog.CallBack
    val oldBookUrl get() = callBack?.oldBook?.bookUrl
    val results: ChangeSourceAdapter by lazy { ChangeSourceAdapter(this) }
    val chapterMode get() = this is ChangeChapterSourceDialog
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
            appDb.bookSourceDao.flowEnabledGroups().conflate().collect {
                groups = it.distinct()
                results.updatePanel()
            }
        }
        viewModel.searchFinishCallback = { empty ->
            val group = AppConfig.searchGroup
            if (empty && group.isNotEmpty()) owner.lifecycleScope.launch {
                context?.alert("搜索结果为空") {
                    setMessage("${group}分组搜索结果为空,是否切换到全部分组")
                    val all = {
                        AppConfig.searchGroup = ""
                        results.updatePanel()
                        viewModel.startSearch()
                    }
                    if (chapterMode) {
                        noButton()
                        yesButton { all() }
                    } else {
                        cancelButton()
                        okButton { all() }
                    }
                }
            }
        }
    }

    override fun onDestroyView() {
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
            viewModel.autoChangeSource(callBack?.oldBook?.type) { book, toc, source ->
                callBack?.changeTo(source, book, toc)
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
