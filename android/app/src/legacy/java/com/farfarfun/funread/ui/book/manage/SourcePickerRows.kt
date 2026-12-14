package com.farfarfun.funread.ui.book.manage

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
