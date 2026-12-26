package com.farfarfun.funread.ui.book.manage

import android.os.Bundle
import android.view.MenuItem
import androidx.activity.viewModels
import androidx.appcompat.widget.PopupMenu
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.databinding.ActivityArrangeBookBinding
import com.farfarfun.funread.api.ShelfGroupSelection
import com.farfarfun.funread.api.isUserGroupId
import com.farfarfun.funread.api.shelfBooks
import com.farfarfun.funread.api.shelfGroups
import com.farfarfun.funread.api.shelfFilter
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.base.confirmBookRemoval
import com.farfarfun.funread.ui.book.group.GroupManageDialog
import com.farfarfun.funread.ui.book.group.GroupSelectDialog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.widget.SelectActionBar
import com.farfarfun.funread.ui.widget.dialog.WaitDialog
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

/**
 * 书架管理
 */
abstract class BookshelfManageHost :
    VMBaseActivity<ActivityArrangeBookBinding, BookshelfManageViewModel>(),
    PopupMenu.OnMenuItemClickListener,
    SelectActionBar.CallBack,
    SourcePickerDialog.Callback,
    GroupSelectDialog.CallBack {

    override val binding by viewBinding(ActivityArrangeBookBinding::inflate)
    override val viewModel by viewModels<BookshelfManageViewModel>()
    val groupList: ArrayList<BookGroup> = arrayListOf()
    private val groupRequestCode = 22
    private val addToGroupRequestCode = 34
    protected lateinit var adapter: BookAdapter
    protected abstract fun initSearchView()
    protected abstract fun upTitle()
    protected abstract fun upMenu()
    private var query = ""
    private var booksFlowJob: Job? = null
    private var loadedGroup: Long? = null
    private var loadedSort: Int? = null
    private var books: List<Book>? = null
    private val waitDialog by lazy { WaitDialog(this) }
    private val exportDir = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportPath(this, uri.toString()).show(this)
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (savedInstanceState == null) viewModel.groupId = intent.getLongExtra("groupId", BookGroup.IdAll)
        adapter = BookAdapter.attach(this, binding)
        initSearchView()
        initOtherView()
        initGroupData()
    }

    override fun observeLiveBus() {
        viewModel.batchChangeSourceState.observe(this) {
            if (it) {
                waitDialog.setText(R.string.change_source_batch)
                waitDialog.show()
            } else {
                waitDialog.dismiss()
            }
        }
        viewModel.batchChangeSourceProcessLiveData.observe(this) {
            waitDialog.setText(it)
        }
    }

    override fun selectAll(selectAll: Boolean) {
        adapter.selectBooks(selectAll)
    }

    override fun revertSelection() {
        adapter.revertSelection()
    }

    override fun onClickSelectBarMainAction() {
        selectGroup(groupRequestCode, 0)
    }

    private fun initOtherView() {
        waitDialog.setOnCancelListener {
            viewModel.cancelChangeSource()
        }
    }

    private fun initGroupData() {
        lifecycleScope.launch {
            shelfGroups().catch {
                AppLog.put("书架管理界面获取分组数据失败\n${it.localizedMessage}", it)
                emit(emptyList())
            }.flowOn(IO).conflate().collect {
                groupList.clear()
                groupList.addAll(it)
                upBookDataByGroupId()
                adapter.redraw()
                upMenu()
            }
        }
    }

    private fun upBookDataByGroupId() {
        if (viewModel.groupId.isUserGroupId() && groupList.none { it.groupId == viewModel.groupId }) {
            viewModel.groupId = BookGroup.IdAll
        }
        val id = viewModel.groupId
        val group = groupList.firstOrNull { it.groupId == id }
        viewModel.groupName = group?.groupName ?: getString(R.string.no_group)
        upTitle()
        val bookSort = group?.getRealBookSort() ?: AppConfig.bookshelfSort
        if (loadedGroup == id && loadedSort == bookSort && booksFlowJob?.isActive == true) return
        booksFlowJob?.cancel()
        if (loadedGroup != null && loadedGroup != id) {
            books = emptyList()
            adapter.selectBooks(false)
            upBookData()
        }
        loadedGroup = id
        loadedSort = bookSort
        booksFlowJob = lifecycleScope.launch {
            shelfBooks(id, bookSort).catch {
                AppLog.put("书架管理界面获取书籍列表失败\n${it.localizedMessage}", it)
            }.flowOn(IO)
                .conflate().collect {
                    books = it
                    adapter.setDrag(bookSort == 3)
                    upBookData()
                }
        }
    }

    internal fun filterBooks(value: String) {
        query = value
        upBookData()
    }

    internal fun switchGroup(group: BookGroup) {
        viewModel.groupId = group.groupId
        upBookDataByGroupId()
    }

    private fun upBookData() {
        books?.let { adapter.setItems(it.shelfFilter(query)) }
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_group_manage -> showDialogFragment<GroupManageDialog>()
            R.id.menu_open_book_info_by_click_title -> {
                item.isChecked = !item.isChecked
                AppConfig.openBookInfoByClickTitle = item.isChecked
                adapter.redraw()
            }

            R.id.menu_export_all_use_book_source -> viewModel.saveAllUseBookSourceToFile { file ->
                exportDir.launch {
                    mode = HandleFileContract.EXPORT
                    fileData = HandleFileContract.FileData(
                        "bookSource.json",
                        file,
                        "application/json"
                    )
                }
            }

            else -> if (item.groupId == R.id.menu_group) {
                groupList.firstOrNull { it.groupName == item.title.toString() }?.let(::switchGroup)
            }
        }
        return super.onCompatOptionsItemSelected(item)
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_del_selection -> alertDelSelection()
            R.id.menu_update_enable ->
                viewModel.upCanUpdate(adapter.selection, true)

            R.id.menu_update_disable ->
                viewModel.upCanUpdate(adapter.selection, false)

            R.id.menu_add_to_group -> selectGroup(addToGroupRequestCode, 0)
            R.id.menu_change_source -> showDialogFragment<SourcePickerDialog>()
            R.id.menu_clear_cache -> viewModel.clearCache(adapter.selection)
            R.id.menu_check_selected_interval -> adapter.checkSelectedInterval()
        }
        return false
    }

    private fun alertDelSelection() {
        val targets = adapter.selection.map { it.copy() }
        if (targets.isEmpty()) return
        confirmBookRemoval(showFileChoice = true) { deleteFile ->
            viewModel.deleteBook(targets, deleteFile)
        }
    }

    fun selectGroup(requestCode: Int, groupId: Long) {
        val targets = if (requestCode == adapter.groupRequestCode) listOfNotNull(adapter.actionItem)
            else adapter.selection
        if (targets.isEmpty()) return
        viewModel.prepareGroups(targets)
        showDialogFragment(GroupSelectDialog(groupId, requestCode))
    }

    override fun upGroup(requestCode: Int, selection: ShelfGroupSelection) {
        viewModel.setGroups(selection, append = requestCode == addToGroupRequestCode)
    }

    fun reorder(changes: Map<String, Int>) = viewModel.reorder(changes)

    fun deleteBook(book: Book) {
        val target = book.copy()
        confirmBookRemoval(target.isLocal, negative = 0) { deleteFile ->
            viewModel.deleteBook(listOf(target), deleteFile)
        }
    }

    fun openBook(book: Book) {
        startActivity<BookInfoActivity> {
            putExtra("name", book.name)
            putExtra("author", book.author)
        }
    }

    override fun sourceOnClick(sourceUrl: String) {
        viewModel.changeSource(adapter.selection, sourceUrl)
    }

}
