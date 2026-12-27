package com.farfarfun.funread.ui.book.cache

import android.os.Bundle
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.actionRow
import com.farfarfun.funread.R
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.CharsetSetting
import com.farfarfun.funread.base.chooseCharset
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.api.cacheBooks
import com.farfarfun.funread.api.downloadableBooks
import com.farfarfun.funread.api.shelfGroups
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.databinding.ActivityCacheBookBinding
import com.farfarfun.funread.api.shelfGroupSort
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.service.ExportBookService
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.checkWrite
import com.farfarfun.funread.utils.enableCustomExport
import com.farfarfun.funread.utils.flowWithLifecycleAndDatabaseChange
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startService
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * cache/download 缓存界面
 */
class CacheActivity : VMBaseActivity<ActivityCacheBookBinding, CacheViewModel>() {

    override val binding by viewBinding(ActivityCacheBookBinding::inflate)
    override val viewModel by viewModels<CacheViewModel>()

    private val exportBookPathKey = "exportBookPath"
    private val exportTypes = arrayListOf("txt", "epub")
    internal val adapter: CacheAdapter by lazy { CacheAdapter(this) }
    private var booksFlowJob: Job? = null
    internal val groupList: ArrayList<BookGroup> = arrayListOf()
    internal var groupId: Long = -1
        private set
    internal val subtitle get() = groupList.firstOrNull { it.groupId == groupId }?.groupName ?: getString(R.string.no_group)
    private var exportTarget: String? = null
    private var folderOnly = true

    private val exportDir = registerForActivityResult(HandleFileContract()) { result ->
        var isReadyPath = false
        var dirPath = ""
        result.uri?.let { uri ->
            if (uri.isContentScheme()) {
                ACache.get().put(exportBookPathKey, uri.toString())
                dirPath = uri.toString()
                isReadyPath = true
            } else {
                uri.path?.let { path ->
                    ACache.get().put(exportBookPathKey, path)
                    dirPath = path
                    isReadyPath = true
                }
            }
        }
        if (!isReadyPath) {
            return@registerForActivityResult
        }
        if (!folderOnly) {
            folderOnly = true
            exportTo(dirPath, exportTarget)
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putLong("cacheGroup", groupId)
        outState.putString("exportTarget", exportTarget)
        outState.putBoolean("folderOnly", folderOnly)
        super.onSaveInstanceState(outState)
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        groupId = savedInstanceState?.getLong("cacheGroup") ?: intent.getLongExtra("groupId", -1)
        exportTarget = savedInstanceState?.getString("exportTarget")
        folderOnly = savedInstanceState?.getBoolean("folderOnly", true) ?: true
        adapter.attach(binding)
        initGroupData()
        initBookData()
    }

    internal fun exportActions() = listOf(
        actionRow(R.string.export_all),
        actionRow(R.string.replace_purify, AppConfig.exportUseReplace),
        actionRow(R.string.custom_export_section, AppConfig.enableCustomExport),
        actionRow(R.string.export_to_web_dav, AppConfig.exportToWebDav),
        actionRow(R.string.export_no_chapter_name, AppConfig.exportNoChapterName),
        actionRow(R.string.export_pics_file, AppConfig.exportPictureFile),
        actionRow(R.string.parallel_export_book, AppConfig.parallelExportBook),
        actionRow(R.string.export_folder), actionRow(R.string.export_file_name),
        actionRow(R.string.export_type, title = "${getString(R.string.export_type)}(${getTypeName()})"),
        actionRow(R.string.export_charset, title = "${getString(R.string.export_charset)}(${AppConfig.exportCharset})"),
        actionRow(R.string.log)
    )

    internal fun runExportAction(id: Int) {
        when (id) {
            R.string.export_all -> exportAll()
            R.string.replace_purify -> AppConfig.exportUseReplace = !AppConfig.exportUseReplace
            R.string.custom_export_section -> AppConfig.enableCustomExport = !AppConfig.enableCustomExport
            R.string.export_no_chapter_name -> AppConfig.exportNoChapterName = !AppConfig.exportNoChapterName
            R.string.export_to_web_dav -> AppConfig.exportToWebDav = !AppConfig.exportToWebDav
            R.string.export_pics_file -> AppConfig.exportPictureFile = !AppConfig.exportPictureFile
            R.string.parallel_export_book -> AppConfig.parallelExportBook = !AppConfig.parallelExportBook
            R.string.export_folder -> {
                selectExportFolder(null, only = true)
            }

            R.string.export_file_name -> alertExportFileName()
            R.string.export_type -> chooseOption(R.string.export_type, exportTypes) { AppConfig.exportType = it }
            R.string.export_charset -> showCharsetConfig()
            R.string.log -> showDialogFragment<AppLogDialog>()
        }
    }

    internal fun changeGroup(id: Long) {
        if (groupList.none { it.groupId == id }) return
        groupId = id
        adapter.toolbar(subtitle)
        initBookData()
    }

    internal fun download(all: Boolean) {
        if (CacheBook.isRun) {
            CacheBook.stop(this)
            return
        }
        val selected = adapter.getItems().downloadableBooks().mapTo(hashSetOf()) { it.bookUrl }
        readerConfirmation(R.string.draw, getString(R.string.sure_cache_book), R.string.yes) { accepted ->
            if (accepted != true) return@readerConfirmation
            for (book in adapter.getItems().downloadableBooks()) {
                if (book.bookUrl in selected) {
                    CacheBook.start(this, book, if (all) 0 else book.durChapterIndex, book.lastChapterIndex)
                }
            }
        }
    }

    internal fun toggleDownload(book: Book) {
        if (CacheBook.cacheBookMap[book.bookUrl]?.isStop() == false) {
            CacheBook.remove(this, book.bookUrl)
        } else {
            CacheBook.start(this, book, 0, book.lastChapterIndex)
        }
    }

    private fun initBookData() {
        booksFlowJob?.cancel()
        booksFlowJob = lifecycleScope.launch {
            cacheBooks(groupId, shelfGroupSort(groupId)).flowWithLifecycleAndDatabaseChange(
                lifecycle, table = AppDatabase.BOOK_TABLE_NAME
            ).catch {
                AppLog.put("缓存管理界面获取书籍列表失败\n${it.localizedMessage}", it)
            }.flowOn(IO).conflate().collect { books ->
                adapter.setItems(books)
                viewModel.loadCacheFiles(books)
            }
        }
    }

    private fun initGroupData() {
        lifecycleScope.launch {
            shelfGroups().catch {
                AppLog.put("缓存管理界面获取分组数据失败\n${it.localizedMessage}", it)
            }.flowOn(IO).conflate().collect {
                groupList.clear()
                groupList.addAll(it)
                adapter.refresh()
                adapter.toolbar(subtitle)
            }
        }
    }

    private fun notifyItemChanged(bookUrl: String) {
        kotlin.runCatching {
            adapter.getItems().forEachIndexed { index, book ->
                if (bookUrl == book.bookUrl) {
                    adapter.refresh(index)
                    return
                }
            }
        }
    }

    override fun observeLiveBus() {
        viewModel.upAdapterLiveData.observe(this) {
            notifyItemChanged(it)
        }
        observeEvent<String>(EventBus.EXPORT_BOOK) {
            notifyItemChanged(it)
        }
        observeEvent<String>(EventBus.UP_DOWNLOAD) {
            notifyItemChanged(it)
        }
        observeEvent<String>(EventBus.UP_DOWNLOAD_STATE) {
            adapter.toolbar(subtitle)
        }
        observeEvent<Pair<Book, BookChapter>>(EventBus.SAVE_CONTENT) { (book, chapter) ->
            viewModel.contentSaved(book.bookUrl, chapter.url)
            notifyItemChanged(book.bookUrl)
        }
    }

    fun export(position: Int) {
        val book = adapter.getItem(position) ?: return
        chooseExport(book.bookUrl)
    }

    private fun exportAll() = chooseExport(null)

    private fun chooseExport(url: String?) {
        val path = ACache.get().getAsString(exportBookPathKey)
        lifecycleScope.launch {
            if (path.isNullOrEmpty() || withContext(IO) { !FileDoc.fromDir(path).checkWrite() }) {
                selectExportFolder(url)
            } else exportTo(path, url)
        }
    }

    private fun exportTo(path: String, url: String?) {
        if (url != null && enableCustomExport()) configExportSection(path, url)
        else startExport(path, url)
    }

    private fun selectExportFolder(url: String?, only: Boolean = false) {
        val default = arrayListOf<SelectItem<Int>>()
        val path = ACache.get().getAsString(exportBookPathKey)
        if (!path.isNullOrEmpty()) default.add(SelectItem(path, -1))
        exportTarget = url
        folderOnly = only
        exportDir.launch { otherActions = default }
    }

    internal fun startExport(path: String, url: String?, scope: String? = null, size: Int = 1) {
        val targets = adapter.getItems().filter { url == null || it.bookUrl == url }
        if (targets.isEmpty()) return toastOnUi(R.string.no_book)
        val type = if (scope != null) "epub" else getTypeName()
        for (book in targets) {
            startService<ExportBookService> {
                action = IntentAction.start
                putExtra("bookUrl", book.bookUrl)
                putExtra("exportType", type)
                putExtra("exportPath", path)
                if (scope != null) {
                    putExtra("epubSize", size)
                    putExtra("epubScope", scope)
                }
            }
        }
    }

    private fun getTypeName(): String {
        return exportTypes.getOrElse(AppConfig.exportType) {
            exportTypes[0]
        }
    }

    private fun showCharsetConfig() {
        chooseCharset(CharsetSetting.Export)
    }

    val cacheChapters: HashMap<String, HashSet<String>>
        get() = viewModel.cacheChapters

    fun exportProgress(bookUrl: String): Int? {
        return ExportBookService.exportProgress[bookUrl]
    }

    fun exportMsg(bookUrl: String): String? {
        return ExportBookService.exportMsg[bookUrl]
    }

}
