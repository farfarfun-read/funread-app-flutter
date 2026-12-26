package com.farfarfun.funread.ui.book.cache

import android.annotation.SuppressLint
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.ProgressBar
import android.widget.TextView
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.R
import com.farfarfun.funread.base.adapter.DiffRecyclerAdapter
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ItemDownloadBinding
import com.farfarfun.funread.databinding.ActivityCacheBookBinding
import com.farfarfun.funread.utils.applyNavigationBarPadding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.visible

class CacheAdapter(private val callBack: CacheActivity) :
    DiffRecyclerAdapter<Book, ItemDownloadBinding>(callBack) {

    internal val nativeToolbar = true
    private lateinit var binding: ActivityCacheBookBinding

    internal fun toolbar(subtitle: String) {
        if (::binding.isInitialized) binding.titleBar.subtitle = subtitle
    }

    fun attach(binding: ActivityCacheBookBinding) {
        this.binding = binding
        binding.recyclerView.layoutManager = LinearLayoutManager(context)
        binding.recyclerView.adapter = this
        binding.recyclerView.applyNavigationBarPadding()
    }

    @SuppressLint("NotifyDataSetChanged")
    fun refresh(index: Int? = null) {
        if (index == null) notifyDataSetChanged() else notifyItemChanged(index, true)
    }

    override val diffItemCallback: DiffUtil.ItemCallback<Book>
        get() = object : DiffUtil.ItemCallback<Book>() {
            override fun areItemsTheSame(oldItem: Book, newItem: Book): Boolean {
                return oldItem.bookUrl == newItem.bookUrl
            }

            override fun areContentsTheSame(oldItem: Book, newItem: Book): Boolean {
                return oldItem.name == newItem.name
                        && oldItem.author == newItem.author
            }

        }

    override fun getViewBinding(parent: ViewGroup): ItemDownloadBinding {
        return ItemDownloadBinding.inflate(inflater, parent, false)
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemDownloadBinding,
        item: Book,
        payloads: MutableList<Any>
    ) {
        binding.run {
            if (payloads.isEmpty()) {
                tvName.text = item.name
                tvAuthor.text = context.getString(R.string.author_show, item.getRealAuthor())
                if (item.isLocal) {
                    tvDownload.setText(R.string.local_book)
                } else {
                    val cs = callBack.cacheChapters[item.bookUrl]
                    if (cs == null) {
                        tvDownload.setText(R.string.loading)
                    } else {
                        tvDownload.text =
                            context.getString(
                                R.string.download_count,
                                cs.size,
                                item.totalChapterNum
                            )
                    }
                }
            } else {
                if (item.isLocal) {
                    tvDownload.setText(R.string.local_book)
                } else {
                    val cacheSize = callBack.cacheChapters[item.bookUrl]?.size ?: 0
                    tvDownload.text =
                        context.getString(R.string.download_count, cacheSize, item.totalChapterNum)
                }
            }
            upDownloadIv(ivDownload, item)
            upExportInfo(tvMsg, progressExport, item)
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemDownloadBinding) {
        binding.run {
            ivDownload.setOnClickListener {
                getItem(holder.layoutPosition)?.let(callBack::toggleDownload)
            }
            tvExport.setOnClickListener {
                callBack.export(holder.layoutPosition)
            }
        }
    }

    private fun upDownloadIv(iv: ImageView, book: Book) {
        if (book.isLocal) {
            iv.gone()
        } else {
            iv.visible()
            CacheBook.cacheBookMap[book.bookUrl]?.let {
                if (!it.isStop()) {
                    iv.setImageResource(R.drawable.ic_stop_black_24dp)
                } else {
                    iv.setImageResource(R.drawable.ic_play_24dp)
                }
            } ?: let {
                iv.setImageResource(R.drawable.ic_play_24dp)
            }
        }
    }

    private fun upExportInfo(msgView: TextView, progressView: ProgressBar, book: Book) {
        val msg = callBack.exportMsg(book.bookUrl)
        if (msg != null) {
            msgView.text = msg
            msgView.visible()
            progressView.gone()
            return
        }
        msgView.gone()
        val progress = callBack.exportProgress(book.bookUrl)
        if (progress != null) {
            progressView.max = book.totalChapterNum
            progressView.progress = progress
            progressView.visible()
            return
        }
        progressView.gone()
    }

}
