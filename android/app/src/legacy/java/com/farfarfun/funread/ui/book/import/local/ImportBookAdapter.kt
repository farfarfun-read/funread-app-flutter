package com.farfarfun.funread.ui.book.import.local

import android.annotation.SuppressLint
import android.content.Context
import android.view.ViewGroup
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.databinding.ActivityImportBookBinding
import com.farfarfun.funread.R
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.databinding.ItemImportBookBinding
import com.farfarfun.funread.utils.ConvertUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.invisible
import com.farfarfun.funread.utils.visible


class ImportBookAdapter(context: Context, val callBack: CallBack) :
    RecyclerAdapter<ImportBook, ItemImportBookBinding>(context) {
    companion object {
        fun attach(host: ImportBookActivity, binding: ActivityImportBookBinding): ImportBookAdapter {
            val adapter = ImportBookAdapter(host, host)
            binding.recyclerView.layoutManager = LinearLayoutManager(host)
            binding.recyclerView.adapter = adapter
            binding.recyclerView.recycledViewPool.setMaxRecycledViews(0, 15)
            binding.selectActionBar.setMainActionText(R.string.add_to_bookshelf)
            binding.selectActionBar.inflateMenu(R.menu.import_book_sel)
            binding.selectActionBar.setOnMenuItemClickListener(host)
            binding.selectActionBar.setCallBack(host)
            return adapter
        }
    }

    val selected = hashSetOf<ImportBook>()
    var checkableCount = 0

    override fun getViewBinding(parent: ViewGroup): ItemImportBookBinding {
        return ItemImportBookBinding.inflate(inflater, parent, false)
    }

    override fun onCurrentListChanged() {
        upCheckableCount()
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemImportBookBinding,
        item: ImportBook,
        payloads: MutableList<Any>
    ) {
        binding.run {
            if (payloads.isEmpty()) {
                if (item.isDir) {
                    ivIcon.setImageResource(R.drawable.ic_folder)
                    ivIcon.visible()
                    cbSelect.invisible()
                    llBrief.gone()
                    cbSelect.isChecked = false
                } else {
                    if (item.isOnBookShelf) {
                        ivIcon.setImageResource(R.drawable.ic_book_has)
                        ivIcon.visible()
                        cbSelect.invisible()
                    } else {
                        ivIcon.invisible()
                        cbSelect.visible()
                    }
                    llBrief.visible()
                    tvTag.text = item.name.substringAfterLast(".")
                    tvSize.text = ConvertUtils.formatFileSize(item.size)
                    tvDate.text = AppConst.dateFormat.format(item.lastModified)
                    cbSelect.isChecked = selected.contains(item)
                }
                tvName.text = item.name
            } else {
                cbSelect.isChecked = selected.contains(item)
            }
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemImportBookBinding) {
        holder.itemView.setOnClickListener {
            getItem(holder.layoutPosition)?.let {
                if (it.isDir) {
                    callBack.nextDoc(it.file)
                } else if (!it.isOnBookShelf) {
                    if (!selected.contains(it)) {
                        selected.add(it)
                    } else {
                        selected.remove(it)
                    }
                    notifyItemChanged(holder.layoutPosition, true)
                    callBack.upCountView()
                } else {
                    /* 点击开始阅读 */
                    callBack.startRead(it.file)
                }
            }
        }
    }

    private fun upCheckableCount() {
        checkableCount = 0
        getItems().forEach {
            if (!it.isDir && !it.isOnBookShelf) {
                checkableCount++
            }
        }
        callBack.upCountView()
    }

    @SuppressLint("NotifyDataSetChanged")
    fun selectAll(selectAll: Boolean) {
        if (selectAll) {
            getItems().forEach {
                if (!it.isDir && !it.isOnBookShelf) {
                    selected.add(it)
                }
            }
        } else {
            selected.clear()
        }
        notifyDataSetChanged()
        callBack.upCountView()
    }

    fun revertSelection() {
        getItems().forEach {
            if (!it.isDir && !it.isOnBookShelf) {
                if (selected.contains(it)) {
                    selected.remove(it)
                } else {
                    selected.add(it)
                }
            }
        }
        notifyItemRangeChanged(0, itemCount, true)
        callBack.upCountView()
    }

    fun removeSelection(files: Set<ImportBook>) {
        for (i in getItems().lastIndex downTo 0) {
            if (getItem(i) in files) {
                removeItem(i)
            }
        }
        selected.removeAll(files)
        callBack.upCountView()
    }

    interface CallBack {
        fun nextDoc(fileDoc: FileDoc)
        fun upCountView()
        fun startRead(fileDoc: FileDoc)
    }

}
