package com.farfarfun.funread.ui.book.changecover

import android.view.ViewGroup
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.base.adapter.DiffRecyclerAdapter
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.databinding.ItemCoverBinding


class CoverAdapter(private val callBack: ChangeCoverDialog) :
    DiffRecyclerAdapter<SearchBook, ItemCoverBinding>(callBack.requireContext()) {

    fun attach(view: RecyclerView) {
        view.layoutManager = GridLayoutManager(context, 3)
        view.adapter = this
    }

    override val diffItemCallback: DiffUtil.ItemCallback<SearchBook>
        get() = object : DiffUtil.ItemCallback<SearchBook>() {
            override fun areItemsTheSame(oldItem: SearchBook, newItem: SearchBook): Boolean {
                return oldItem.bookUrl == newItem.bookUrl
            }

            override fun areContentsTheSame(oldItem: SearchBook, newItem: SearchBook): Boolean {
                return oldItem.originName == newItem.originName
                        && oldItem.coverUrl == newItem.coverUrl
            }

        }

    override fun getViewBinding(parent: ViewGroup): ItemCoverBinding {
        return ItemCoverBinding.inflate(inflater, parent, false)
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemCoverBinding,
        item: SearchBook,
        payloads: MutableList<Any>
    ) = binding.run {
        ivCover.load(item.coverUrl, item.name, item.author, false, item.origin)
        tvSource.text = item.originName
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemCoverBinding) {
        holder.itemView.apply {
            setOnClickListener {
                getItem(holder.layoutPosition)?.let {
                    callBack.changeTo(it.coverUrl ?: "")
                }
            }
        }
    }
}
