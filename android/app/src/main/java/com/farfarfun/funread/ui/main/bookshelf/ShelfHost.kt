package com.farfarfun.funread.ui.main.bookshelf

import android.os.Bundle
import android.view.MenuItem
import androidx.appcompat.widget.PopupMenu
import androidx.fragment.app.activityViewModels
import androidx.fragment.app.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.api.restoreAllGroup
import com.farfarfun.funread.api.shelfBooks
import com.farfarfun.funread.api.visibleShelfGroups
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.base.coverSettings
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.book.cache.CacheActivity
import com.farfarfun.funread.ui.book.group.GroupEditDialog
import com.farfarfun.funread.ui.book.group.GroupManageDialog
import com.farfarfun.funread.ui.book.import.local.ImportBookActivity
import com.farfarfun.funread.ui.book.import.remote.RemoteBookActivity
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.manage.BookshelfManageActivity
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.ui.main.MainViewModel
import com.farfarfun.funread.ui.widget.dialog.WaitDialog
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.readText
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.startActivityForBook
import com.farfarfun.funread.utils.toTimeAgo
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

class ShelfHost : ReaderTab() {
    private var folders = AppConfig.bookGroupStyle == 1
    val activityViewModel by activityViewModels<MainViewModel>()
    private val viewModel by viewModels<BookshelfViewModel>()

    private val importBookshelf = registerForActivityResult(HandleFileContract()) {
        kotlin.runCatching {
            it.uri?.readText(requireContext())?.let { text ->
                viewModel.importBookshelf(text, groupId)
            }
        }.onFailure {
            toastOnUi(it.localizedMessage ?: "ERROR")
        }
    }
    private val exportResult = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportPath(requireContext(), uri.toString()).show(this)
        }
    }
    private val waitDialog by lazy {
        WaitDialog(requireContext()).apply {
            setOnCancelListener {
                viewModel.cancelAdd()
            }
        }
    }

    private fun selectItem(item: MenuItem) {
        when (item.itemId) {
            R.id.menu_remote -> startActivity<RemoteBookActivity>()
            R.id.menu_search -> startActivity<SearchActivity>()
            R.id.menu_update_toc -> activityViewModel.upToc(books)
            R.id.menu_bookshelf_layout -> configBookshelf()
            R.id.menu_group_manage -> showDialogFragment<GroupManageDialog>()
            R.id.menu_add_local -> startActivity<ImportBookActivity>()
            R.id.menu_add_url -> showAddBookByUrlAlert()
            R.id.menu_bookshelf_manage -> startActivity<BookshelfManageActivity> {
                putExtra("groupId", groupId)
            }

            R.id.menu_download -> startActivity<CacheActivity> {
                putExtra("groupId", groupId)
            }

            R.id.menu_export_bookshelf -> viewModel.exportBookshelf(books) { file ->
                exportResult.launch {
                    mode = HandleFileContract.EXPORT
                    fileData =
                        HandleFileContract.FileData("bookshelf.json", file, "application/json")
                }
            }

            R.id.menu_import_bookshelf -> importBookshelfAlert(groupId)
            R.id.menu_log -> showDialogFragment<AppLogDialog>()
        }
    }

    private fun showAddBookByUrlAlert() {
        TextPrompt(R.string.add_book_url, "url") { url, _ ->
            waitDialog.setText("添加中...")
            waitDialog.show()
            viewModel.addBookByUrl(url)
        }.show(this)
    }

    fun configBookshelf() = showDialogFragment<ShelfSettingsDialog>()

    private fun importBookshelfAlert(groupId: Long) {
        TextPrompt(R.string.import_bookshelf, "url/json", extra = R.string.select_file to {
            importBookshelf.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }
        }) { source, _ -> viewModel.importBookshelf(source, groupId) }.show(this)
    }

    override val labels = mapOf(
        "empty" to R.string.bookshelf_empty, "cover" to R.string.img_cover, "title" to R.string.bookshelf,
        "search" to R.string.search, "more" to androidx.appcompat.R.string.abc_action_menu_overflow_description
    )
    private fun actions() =
        PopupMenu(requireContext(), requireActivity().window.decorView).apply {
            inflate(R.menu.main_bookshelf)
        }.menu

    override fun settings(): Map<String, Any> {
        val actions = actions()
        return mapOf(
            "shelf" to snapshot(), "search" to R.id.menu_search,
            "icon" to requireContext().drawableBytes(R.drawable.ic_search),
            "actions" to (0 until actions.size()).map { actions.getItem(it) }
                .filter { it.isVisible && it.itemId != R.id.menu_search }
                .associate { it.itemId to it.title.toString() }
        )
    }

    private fun coverState() = Triple(BookCover.defaultDrawable, AppConfig.useDefaultCover,
        BookCover.drawBookName to BookCover.drawBookAuthor)
    private var artwork = coverState()

    override fun onResume() {
        super.onResume()
        val current = coverState()
        if (artwork == current) return
        artwork = current
        lifecycleScope.launch {
            val data = requireContext().coverSettings(128)
            if (artwork == current) channel.invokeMethod("artwork", data)
        }
    }

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "artwork" -> requireContext().coverSettings(128)
        "preview" -> preview(call)
        "item" -> actions().findItem(call.arguments as Int)?.takeIf { it.isVisible && it.isEnabled }
            ?.let(::selectItem)
        else -> action(call)
    }

    private var groups = emptyList<BookGroup>()
    private var dataJob: Job? = null
    private var selected = 0
    private val group get() = groups.firstOrNull { it.groupId == groupId }

    private var groupId = if (folders) BookGroup.IdRoot else BookGroup.IdAll
    private var books = emptyList<Book>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        viewModel.addBookProgressLiveData.observe(this) { count ->
            if (count < 0) waitDialog.dismiss() else waitDialog.setText("添加中... ($count)")
        }
        observeEvent<String>(EventBus.UP_BOOKSHELF) { key ->
            if (books.any { it.bookUrl == key }) publish()
        }
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                visibleShelfGroups().collect { upGroup(it) }
            }
        }
        upSort()
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (isActive) {
                    delay(30000)
                    if (showUpdateTime()) publish()
                }
            }
        }
    }

    fun refreshStyle() {
        val next = AppConfig.bookGroupStyle == 1
        if (folders == next) return
        folders = next
        selected = 0
        groupId = if (folders) BookGroup.IdRoot else BookGroup.IdAll
        books = emptyList()
        upGroup(groups)
    }

    private fun upGroup(data: List<BookGroup>) {
        groups = data
        if (folders) {
            selectGroup(group?.groupId ?: BookGroup.IdRoot)
        } else if (data.isEmpty()) {
            selectGroup(BookGroup.IdAll)
            lifecycleScope.launch(Dispatchers.IO) { restoreAllGroup() }
        } else {
            selected = AppConfig.saveTabPosition.takeIf { it in data.indices } ?: 0
            selectGroup(data[selected].groupId)
        }
    }

    private fun selectTab(id: Long) {
        if (folders) return
        val index = groups.indexOfFirst { it.groupId == id }
        if (index < 0) return
        if (id == groupId) {
            toastOnUi("${groups[index].groupName}(${books.size})")
            return
        }
        selected = index
        AppConfig.saveTabPosition = selected
        selectGroup(id)
    }

    private fun selectGroup(id: Long) {
        if (id != groupId) books = emptyList()
        groupId = id
        publish()
        upSort()
    }

    fun upSort() {
        val id = groupId
        val sort = group?.getRealBookSort() ?: AppConfig.bookshelfSort
        dataJob?.cancel()
        dataJob = lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                shelfBooks(id, sort, allowAuthor = !folders).catch {
                    AppLog.put("书架更新出错", it)
                }.flowOn(Dispatchers.Default).conflate().collect {
                    books = it
                    publish()
                    delay(100)
                }
            }
        }
    }

    private fun showUpdateTime() = !folders && AppConfig.showLastUpdateTime && AppConfig.bookshelfLayout == 0

    internal fun publish() {
        channel.invokeMethod("update", snapshot())
    }

    private fun snapshot(): Map<String, Any> {
        val root = folders && groupId == BookGroup.IdRoot
        val items = mutableListOf<Map<String, Any?>>()
        if (root) groups.forEach {
            items.add(mapOf("folder" to it.groupId, "name" to it.groupName, "cover" to it.cover))
        }
        val showTime = showUpdateTime()
        val showUnread = AppConfig.showUnread
        for (book in books) {
            val online = !book.isLocal
            items.add(mapOf(
                "key" to book.bookUrl, "name" to book.name, "author" to book.author,
                "cover" to book.getDisplayCover(), "origin" to book.origin,
                "current" to book.durChapterTitle, "latest" to book.latestChapterTitle,
                "loading" to (online && activityViewModel.isUpdate(book.bookUrl)),
                "unread" to if (showUnread) book.getUnreadChapterNum() else 0,
                "highlight" to (book.lastCheckCount > 0),
                "time" to if (online && showTime) book.latestChapterTime.toTimeAgo() else null
            ))
        }
        return mapOf(
            "items" to items, "group" to groupId,
            "tabs" to if (folders) emptyList() else groups.map { mapOf("id" to it.groupId, "name" to it.groupName) },
            "folderTitle" to if (folders) group?.groupName.orEmpty() else "",
            "refresh" to (group?.enableRefresh ?: true),
            "fast" to (!folders && AppConfig.showBookshelfFastScroller),
            "layout" to (AppConfig.bookshelfLayout.takeIf { it in 0..4 } ?: 0), "eInk" to AppConfig.isEInkMode,
            "position" to selected
        )
    }

    private suspend fun preview(call: MethodCall): ByteArray? {
        if (AppConfig.useDefaultCover) return null
        val path = call.argument<String>("cover") ?: return null
        if (path.isEmpty() || path == "use_default_cover") return null
        val folder = call.argument<Number>("folder")?.toLong()
        val origin = if (folder != null) {
            if (!folders || groupId != BookGroup.IdRoot || groups.none { it.groupId == folder && it.cover == path }) return null
            ""
        } else {
            val key = call.argument<String>("key")
            val source = call.argument<String>("origin")
            books.firstOrNull { it.bookUrl == key && it.origin == source && it.getDisplayCover() == path }?.origin
                ?: return null
        }
        return requireContext().readerImage(origin, path, 128, 179)
    }

    private fun action(call: MethodCall) {
        when (call.method) {
            "refresh" -> if (group?.enableRefresh != false) activityViewModel.upToc(books)
            "tab" -> selectTab((call.arguments as Number).toLong())
            "folder", "editFolder" -> {
                val id = (call.arguments as Number).toLong()
                val target = groups.firstOrNull { it.groupId == id } ?: return
                if (call.method == "editFolder") showDialogFragment(GroupEditDialog(target))
                else if (folders && groupId == BookGroup.IdRoot) selectGroup(id)
            }
            "read", "info" -> {
                val book = books.firstOrNull { it.bookUrl == call.arguments } ?: return
                if (call.method == "read") startActivityForBook(book) else startActivity<BookInfoActivity> {
                    putExtra("name", book.name)
                    putExtra("author", book.author)
                }
            }
            else -> error("Unknown shelf action")
        }
    }

    fun gotoTop() {
        channel.invokeMethod("top", null)
    }

    fun back(): Boolean {
        if (!folders || groupId == BookGroup.IdRoot) return false
        selectGroup(BookGroup.IdRoot)
        return true
    }
}
