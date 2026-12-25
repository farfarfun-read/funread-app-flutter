package com.farfarfun.funread.ui.book.manage

import androidx.appcompat.widget.SearchView
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.R
import android.view.ViewGroup
import androidx.core.view.setPadding
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.databinding.DialogSourcePickerBinding
import com.farfarfun.funread.databinding.Item1lineTextBinding
import com.farfarfun.funread.utils.dpToPx
import splitties.views.onClick

class SourcePickerRows(private val dialog: SourcePickerDialog) :
    RecyclerAdapter<BookSourcePart, Item1lineTextBinding>(dialog.requireContext()) {

    companion object {
        fun attach(dialog: SourcePickerDialog, binding: DialogSourcePickerBinding) = SourcePickerRows(dialog).also {
            binding.toolBar.setBackgroundColor(dialog.primaryColor)
            binding.toolBar.title = "选择书源"
            val searchView = binding.toolBar.findViewById<SearchView>(R.id.search_view)
            searchView.applyTint(dialog.primaryTextColor)
            searchView.isSubmitButtonEnabled = true
            searchView.queryHint = dialog.getString(R.string.search_book_source)
            searchView.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
                override fun onQueryTextSubmit(query: String?): Boolean {
                    return false
                }

                override fun onQueryTextChange(newText: String?): Boolean {
                    dialog.initData(newText)
                    return false
                }
            })
            binding.toolBar.toolbar.apply {
                setOnMenuItemClickListener(dialog)
                inflateMenu(R.menu.source_picker)
                menu.applyTint(dialog.requireContext())
            }
            binding.recyclerView.layoutManager = LinearLayoutManager(dialog.requireContext())
            binding.recyclerView.adapter = it
        }
    }

    override fun getViewBinding(parent: ViewGroup): Item1lineTextBinding {
        return Item1lineTextBinding.inflate(inflater, parent, false).apply {
            root.setPadding(16.dpToPx())
        }
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: Item1lineTextBinding,
        item: BookSourcePart,
        payloads: MutableList<Any>
    ) {
        binding.textView.text = item.getDisPlayNameGroup()
    }

    override fun registerListener(holder: ItemViewHolder, binding: Item1lineTextBinding) {
        binding.root.onClick {
            getItemByLayoutPosition(holder.layoutPosition)?.let {
                dialog.choose(it)
            }
        }
    }

}
