package com.farfarfun.funread.ui.book.manage

import com.farfarfun.funread.R
import com.farfarfun.funread.api.inShelfMask
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ActivityArrangeBookBinding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall

class BookAdapter : RuleListPane<Book>(searchHint = R.string.screen) {
    override val batchActions = listOf(R.string.delete, R.string.allow_update, R.string.disable_update,
        R.string.add_to_group, R.string.change_source_batch, R.string.clear_cache, R.string.check_selected_interval)
    override val checkable = listOf(R.string.open_book_info_by_click_title)
    override val listActions = listOf(R.string.export_all_use_book_source) + checkable
    override fun checkedActions() = if (AppConfig.openBookInfoByClickTitle) checkable else emptyList()

    companion object {
        fun attach(activity: BookshelfManageHost, binding: ActivityArrangeBookBinding): BookAdapter {
            val manager = activity.supportFragmentManager
            return manager.findFragmentById(binding.root.id) as? BookAdapter ?: BookAdapter().also {
                manager.beginTransaction().add(R.id.arrange_books, it).commitNow()
            }
        }
    }

    private val host get() = requireActivity() as BookshelfManageHost
    val groupRequestCode = 12
    var actionItem: Book? = null
    private var manual = false
    override val bookOrder = true
    override val dragDirection get() = if (manual) 0 else null
    override val labels = super.labels + mapOf("main" to R.string.move_to_group, "assign" to R.string.group, "noGroup" to R.string.no_group)
    private var hint: String? = null
    fun updateHint(value: String) {
        hint = value
        if (ready) channel.invokeMethod("hint", value)
    }

    fun updateGroups() {
        if (ready) channel.invokeMethod("shelfGroups", host.groupList.associate { it.groupId.toString() to it.groupName })
    }

    override fun filter(value: String) = host.filterBooks(value)

    override fun settings(): Map<String, Any> {
        return batchSettings() + ruleSettings() + ("books" to true)
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "shelfGroup") {
            val id = call.argument<String>("id")?.toLongOrNull() ?: return null
            host.groupList.firstOrNull { it.groupId == id }?.let(host::switchGroup)
            return null
        }
        val result = super.handle(call)
        if (call.method == "ready") {
            updateGroups()
            hint?.let { channel.invokeMethod("hint", it) }
        }
        return result
    }

    override fun id(row: Book) = row.bookUrl
    override fun order(row: Book) = row.order
    override fun fields(row: Book) = mapOf(
        "name" to row.name,
        "author" to row.author,
        "openTitle" to AppConfig.openBookInfoByClickTitle,
        "origin" to if (row.isLocal) getString(R.string.local_book) else row.originName,
        "groups" to host.groupList.filter { it.inShelfMask(row.group) }
            .joinToString(",") { it.groupName },
        "drag" to manual
    )

    fun setDrag(enabled: Boolean) { manual = enabled }
    fun getItems() = rows
    fun setItems(books: List<Book>) = display(books)
    fun redraw() = refresh()
    fun checkSelectedInterval() = selectInterval()

    override fun reorder(changes: Map<Book, Int>) {
        host.reorder(changes.mapKeys { it.key.bookUrl })
    }

    override fun action(row: Book, call: MethodCall) {
        when (call.method) {
            "open" -> host.openBook(row)
            "delete" -> host.deleteBook(row)
            "assign" -> {
                actionItem = row
                host.selectGroup(groupRequestCode, row.group)
            }
        }
    }
}
