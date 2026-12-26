package com.farfarfun.funread.ui.book.manage

import android.annotation.SuppressLint
import android.view.View
import android.view.ViewGroup
import androidx.core.os.bundleOf
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.api.inShelfMask
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ActivityArrangeBookBinding
import com.farfarfun.funread.databinding.ItemArrangeBookBinding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.ui.widget.recycler.DragSelectTouchHelper
import com.farfarfun.funread.ui.widget.recycler.ItemTouchCallback
import java.util.Collections
import androidx.recyclerview.widget.ItemTouchHelper
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.ui.widget.recycler.VerticalDivider
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.setEdgeEffectColor

class BookAdapter(private val callBack: BookshelfManageHost, private val binding: ActivityArrangeBookBinding) :
    RecyclerAdapter<Book, ItemArrangeBookBinding>(callBack),

    ItemTouchCallback.Callback {
    private val touch = ItemTouchCallback(this)

    companion object {
        fun attach(activity: BookshelfManageHost, binding: ActivityArrangeBookBinding) = BookAdapter(activity, binding).apply {
            binding.selectActionBar.setMainActionText(R.string.move_to_group)
            binding.selectActionBar.inflateMenu(R.menu.bookshelf_menage_sel)
            binding.selectActionBar.setOnMenuItemClickListener(activity)
            binding.selectActionBar.setCallBack(activity)
            val recycler = binding.recyclerView
            recycler.setEdgeEffectColor(activity.primaryColor)
            recycler.layoutManager = LinearLayoutManager(activity)
            recycler.addItemDecoration(VerticalDivider(activity))
            recycler.adapter = this
            setDrag(AppConfig.bookshelfSort == 3)
            val select = DragSelectTouchHelper(dragSelectCallback).setSlideArea(16, 50)
            select.attachToRecyclerView(recycler)
            select.activeSlideSelect()
            ItemTouchHelper(touch).attachToRecyclerView(recycler)
        }
    }

    private fun upSelectCount() = binding.selectActionBar.upCountView(selection.size, getItems().size)

    fun setDrag(enabled: Boolean) { touch.isCanDrag = enabled }

    @SuppressLint("NotifyDataSetChanged")
    fun redraw() = notifyDataSetChanged()

    val groupRequestCode = 12
    private val selectedBooks: HashSet<Book> = hashSetOf()
    var actionItem: Book? = null

    val selection: List<Book>
        get() {
            return getItems().filter {
                selectedBooks.contains(it)
            }
        }

    override fun getViewBinding(parent: ViewGroup): ItemArrangeBookBinding {
        return ItemArrangeBookBinding.inflate(inflater, parent, false)
    }

    override fun onCurrentListChanged() {
        upSelectCount()
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemArrangeBookBinding,
        item: Book,
        payloads: MutableList<Any>
    ) {
        binding.apply {
            root.setBackgroundColor(context.backgroundColor)
            tvName.text = item.name
            tvAuthor.text = item.author
            tvAuthor.visibility = if (item.author.isEmpty()) View.GONE else View.VISIBLE
            tvGroupS.text = getGroupName(item.group)
            checkbox.isChecked = selectedBooks.contains(item)
            if (item.isLocal) {
                tvOrigin.setText(R.string.local_book)
            } else {
                tvOrigin.text = item.originName
            }
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemArrangeBookBinding) {
        binding.apply {
            checkbox.setOnUserCheckedChangeListener { isChecked ->
                getItem(holder.layoutPosition)?.let {
                    if (isChecked) {
                        selectedBooks.add(it)
                    } else {
                        selectedBooks.remove(it)
                    }
                    upSelectCount()
                }
            }
            root.setOnClickListener {
                getItem(holder.layoutPosition)?.let {
                    checkbox.isChecked = !checkbox.isChecked
                    if (checkbox.isChecked) {
                        selectedBooks.add(it)
                    } else {
                        selectedBooks.remove(it)
                    }
                    upSelectCount()
                }
            }
            if (AppConfig.openBookInfoByClickTitle) {
                tvName.setOnClickListener {
                    getItem(holder.layoutPosition)?.let {
                        callBack.openBook(it)
                    }
                }
            }
            tvDelete.setOnClickListener {
                getItem(holder.layoutPosition)?.let {
                    callBack.deleteBook(it)
                }
            }
            tvGroup.setOnClickListener {
                getItem(holder.layoutPosition)?.let {
                    actionItem = it
                    callBack.selectGroup(groupRequestCode, it.group)
                }
            }
        }
    }

    @SuppressLint("NotifyDataSetChanged")
    fun selectBooks(selectAll: Boolean) {
        if (selectAll) {
            getItems().forEach {
                selectedBooks.add(it)
            }
        } else {
            selectedBooks.clear()
        }
        notifyDataSetChanged()
        upSelectCount()
    }

    @SuppressLint("NotifyDataSetChanged")
    fun revertSelection() {
        getItems().forEach {
            if (selectedBooks.contains(it)) {
                selectedBooks.remove(it)
            } else {
                selectedBooks.add(it)
            }
        }
        notifyDataSetChanged()
        upSelectCount()
    }

    fun checkSelectedInterval() {
        val selectedPosition = linkedSetOf<Int>()
        getItems().forEachIndexed { index, it ->
            if (selectedBooks.contains(it)) {
                selectedPosition.add(index)
            }
        }
        val minPosition = Collections.min(selectedPosition)
        val maxPosition = Collections.max(selectedPosition)
        val itemCount = maxPosition - minPosition + 1
        for (i in minPosition..maxPosition) {
            getItem(i)?.let {
                selectedBooks.add(it)
            }
        }
        notifyItemRangeChanged(minPosition, itemCount, bundleOf(Pair("selected", null)))
        upSelectCount()
    }

    private fun getGroupList(groupId: Long): List<String> {
        val groupNames = arrayListOf<String>()
        callBack.groupList.forEach {
            if (it.inShelfMask(groupId)) {
                groupNames.add(it.groupName)
            }
        }
        return groupNames
    }

    private fun getGroupName(groupId: Long): String {
        val groupNames = getGroupList(groupId)
        if (groupNames.isEmpty()) {
            return ""
        }
        return groupNames.joinToString(",")
    }

    private var isMoved = false

    override fun swap(srcPosition: Int, targetPosition: Int): Boolean {
        val srcItem = getItem(srcPosition)
        val targetItem = getItem(targetPosition)
        if (srcItem != null && targetItem != null) {
            if (srcItem.order == targetItem.order) {
                for ((index, item) in getItems().withIndex()) {
                    item.order = index + 1
                }
            } else {
                val pos = srcItem.order
                srcItem.order = targetItem.order
                targetItem.order = pos
            }
        }
        swapItem(srcPosition, targetPosition)
        isMoved = true
        return true
    }

    override fun onClearView(recyclerView: RecyclerView, viewHolder: RecyclerView.ViewHolder) {
        if (isMoved) {
            callBack.reorder(getItems().associate { it.bookUrl to it.order })
        }
        isMoved = false
    }

    val dragSelectCallback: DragSelectTouchHelper.Callback =
        object : DragSelectTouchHelper.AdvanceCallback<Book>(Mode.ToggleAndReverse) {
            override fun currentSelectedId(): MutableSet<Book> {
                return selectedBooks
            }

            override fun getItemId(position: Int): Book {
                return getItem(position)!!
            }

            override fun updateSelectState(position: Int, isSelected: Boolean): Boolean {
                getItem(position)?.let {
                    if (isSelected) {
                        selectedBooks.add(it)
                    } else {
                        selectedBooks.remove(it)
                    }
                    notifyItemChanged(position, bundleOf(Pair("selected", null)))
                    upSelectCount()
                    return true
                }
                return false
            }
        }
}
