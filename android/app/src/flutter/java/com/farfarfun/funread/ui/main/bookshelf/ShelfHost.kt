package com.farfarfun.funread.ui.main.bookshelf

import android.os.Bundle
import android.view.View
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.shelfOrder
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.ui.book.group.GroupEditDialog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.widget.TitleBar
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.startActivityForBook
import com.farfarfun.funread.utils.toTimeAgo
import com.farfarfun.funread.utils.toastOnUi
import com.google.android.material.tabs.TabLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

abstract class ShelfHost(private val folders: Boolean) : BaseBookshelfFragment(
    if (folders) R.layout.fragment_shelf_folders else R.layout.fragment_shelf_tabs
), TabLayout.OnTabSelectedListener {
    private var groups = emptyList<BookGroup>()
    private var dataJob: Job? = null
    private var selected = 0
    private val pane get() = childFragmentManager.findFragmentById(R.id.shelf_pane) as? ShelfPane
    private val bar get() = requireView().findViewById<TitleBar>(R.id.title_bar)
    private val tabs get() = bar.findViewById<TabLayout>(R.id.tab_layout)
    private val group get() = groups.firstOrNull { it.groupId == groupId }

    final override var groupId = if (folders) BookGroup.IdRoot else BookGroup.IdAll
        private set
    final override var books = emptyList<Book>()
        private set

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        setSupportToolbar(bar.toolbar)
        if (!folders) {
            tabs.isTabIndicatorFullWidth = false
            tabs.tabMode = TabLayout.MODE_SCROLLABLE
            tabs.setSelectedTabIndicatorColor(requireContext().accentColor)
        }
        if (pane == null) {
            childFragmentManager.beginTransaction().replace(R.id.shelf_pane, ShelfPane()).commitNow()
        }
        initBookGroupData()
        upSort()
        viewLifecycleOwner.lifecycleScope.launch {
            viewLifecycleOwner.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (isActive) {
                    delay(30000)
                    if (showUpdateTime()) publish()
                }
            }
        }
    }

    override fun observeLiveBus() {
        super.observeLiveBus()
        observeEvent<String>(EventBus.UP_BOOKSHELF) { key ->
            if (view != null && books.any { it.bookUrl == key }) publish()
        }
        observeEvent<String>(EventBus.BOOKSHELF_REFRESH) {
            if (view != null) publish()
        }
    }

    override fun upGroup(data: List<BookGroup>) {
        groups = data
        if (!folders) {
            if (data.isEmpty()) {
                appDb.bookGroupDao.enableGroup(BookGroup.IdAll)
                return
            }
            tabs.removeOnTabSelectedListener(this)
            tabs.removeAllTabs()
            data.forEach { item ->
                val tab = tabs.newTab().setText(item.groupName)
                tabs.addTab(tab, false)
                tab.view.setOnLongClickListener {
                    showDialogFragment(GroupEditDialog(item))
                    true
                }
            }
            selected = AppConfig.saveTabPosition.takeIf { it in data.indices } ?: 0
            tabs.getTabAt(selected)?.select()
            tabs.addOnTabSelectedListener(this)
            selectGroup(data[selected].groupId)
        } else {
            upSort()
        }
    }

    override fun onTabSelected(tab: TabLayout.Tab) {
        selected = tab.position
        AppConfig.saveTabPosition = selected
        groups.getOrNull(selected)?.let { selectGroup(it.groupId) }
    }

    override fun onTabUnselected(tab: TabLayout.Tab) = Unit

    override fun onTabReselected(tab: TabLayout.Tab) {
        group?.let { toastOnUi("${it.groupName}(${books.size})") }
    }

    private fun selectGroup(id: Long) {
        if (id != groupId) books = emptyList()
        groupId = id
        upSort()
    }

    override fun upSort() {
        if (view == null) return
        if (folders) {
            val title = getString(R.string.bookshelf)
            bar.title = group?.let { "$title(${it.groupName})" } ?: title
        }
        val id = groupId
        val sort = group?.getRealBookSort() ?: AppConfig.bookshelfSort
        dataJob?.cancel()
        dataJob = viewLifecycleOwner.lifecycleScope.launch {
            viewLifecycleOwner.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                appDb.bookDao.flowByGroup(id).map { list ->
                    val mode = if (folders) AppConfig.getBookSortByGroupId(id) else sort
                    list.shelfOrder(mode, allowAuthor = !folders)
                }.catch {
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

    private fun publish() {
        pane?.update(snapshot())
    }

    internal fun snapshot(): Map<String, Any> {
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
            "refresh" to (group?.enableRefresh ?: true),
            "fast" to (!folders && AppConfig.showBookshelfFastScroller),
            "layout" to (AppConfig.bookshelfLayout.takeIf { it in 0..4 } ?: 0), "eInk" to AppConfig.isEInkMode,
            "position" to selected, "count" to if (folders) 1 else groups.size
        )
    }

    internal suspend fun preview(call: MethodCall): ByteArray? {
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

    internal fun action(call: MethodCall) {
        when (call.method) {
            "refresh" -> if (group?.enableRefresh != false) activityViewModel.upToc(books)
            "tab" -> if (!folders) tabs.getTabAt(call.arguments as Int)?.select()
            "folder", "editFolder" -> {
                val id = (call.arguments as Number).toLong()
                val target = groups.firstOrNull { it.groupId == id } ?: return
                if (call.method == "folder") selectGroup(id) else showDialogFragment(GroupEditDialog(target))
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

    override fun gotoTop() {
        pane?.scrollToTop()
    }

    fun back(): Boolean {
        if (!folders || groupId == BookGroup.IdRoot) return false
        selectGroup(BookGroup.IdRoot)
        return true
    }
}
