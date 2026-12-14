package com.farfarfun.funread.ui.book.manage

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ActivityArrangeBookBinding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall

class BookAdapter : RuleListPane<Book>(false) {
    companion object {
        fun attach(activity: BookshelfManageActivity, binding: ActivityArrangeBookBinding): BookAdapter {
            binding.recyclerView.visibility = View.GONE
            binding.arrangeBooks.visibility = View.VISIBLE
            val manager = activity.supportFragmentManager
            return manager.findFragmentById(R.id.arrange_books) as? BookAdapter ?: BookAdapter().also {
                manager.beginTransaction().add(R.id.arrange_books, it).commitNow()
            }
        }
    }

    private val host get() = requireActivity() as BookshelfManageActivity
    val groupRequestCode = 12
    var actionItem: Book? = null
    private var manual = false
    override val bookOrder = true
    override val dragDirection get() = if (manual) 0 else null
    override val labels = mapOf("assign" to R.string.group, "noGroup" to R.string.no_group)
    override fun settings() = mapOf("books" to true)
    override fun id(row: Book) = row.bookUrl
    override fun order(row: Book) = row.order
    override fun fields(row: Book) = mapOf(
        "name" to row.name,
        "author" to row.author,
        "openTitle" to AppConfig.openBookInfoByClickTitle,
        "origin" to if (row.isLocal) getString(R.string.local_book) else row.originName,
        "groups" to host.groupList.filter { it.groupId > 0 && it.groupId and row.group > 0 }
            .joinToString(",") { it.groupName },
        "drag" to manual
    )

    fun setDrag(enabled: Boolean) { manual = enabled }
    fun getItems() = rows
    fun setItems(books: List<Book>) = display(books)
    fun redraw() = refresh(full = true)
    fun checkSelectedInterval() = selectInterval()
    fun revertSelection() = selectAll(false)
    fun selectBooks(all: Boolean) {
        if (all) selectAll(true) else {
            selected.clear()
            refresh()
        }
    }

    override fun reorder(changes: Map<Book, Int>) {
        host.updateBook(*changes.map { (book, order) -> book.copy(order = order) }.toTypedArray())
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
