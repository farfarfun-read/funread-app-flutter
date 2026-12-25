package com.farfarfun.funread.ui.book.changesource

import android.view.ViewGroup
import androidx.activity.addCallback
import androidx.core.view.isVisible
import com.farfarfun.funread.databinding.DialogChapterChangeSourceBinding
import com.farfarfun.funread.lib.theme.elevation
import com.farfarfun.funread.R
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.databinding.ItemChapterListBinding
import com.farfarfun.funread.lib.theme.ThemeUtils
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.visible

class ChangeChapterTocAdapter(private val callback: ChangeChapterSourceDialog) :
    RecyclerAdapter<BookChapter, ItemChapterListBinding>(callback.requireContext()) {

    private var durChapterIndex = 0

    private val panel get() = DialogChapterChangeSourceBinding.bind(callback.requireView())

    fun attach() {
        panel.ivHideToc.setOnClickListener { callback.hideChapters() }
        panel.flHideToc.elevation = callback.requireContext().elevation
        callback.activity?.onBackPressedDispatcher?.addCallback(callback.viewLifecycleOwner) {
            if (panel.clToc.isVisible) callback.hideChapters() else callback.dismissAllowingStateLoss()
        }
    }

    fun loading() { panel.loadingToc.isVisible = true }
    fun hide() { panel.clToc.isVisible = false }

    fun show(chapters: List<BookChapter>?, current: Int) {
        val binding = panel
        binding.clToc.isVisible = true
        binding.loadingToc.isVisible = chapters == null
        val list = binding.recyclerViewToc
        if (list.adapter !== this) list.adapter = this
        durChapterIndex = current
        setItems(chapters)
        if (chapters != null) list.scrollToPosition((current - 5).coerceAtLeast(0))
    }

    override fun getViewBinding(parent: ViewGroup): ItemChapterListBinding {
        return ItemChapterListBinding.inflate(inflater, parent, false)
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemChapterListBinding,
        item: BookChapter,
        payloads: MutableList<Any>
    ) {
        binding.run {
            val isDur = durChapterIndex == item.index
            if (isDur) {
                tvChapterName.setTextColor(context.accentColor)
            } else {
                tvChapterName.setTextColor(context.getCompatColor(R.color.primaryText))
            }
            tvChapterName.text = item.title
            if (item.isVolume) {
                //卷名，如第一卷 突出显示
                tvChapterItem.setBackgroundColor(context.getCompatColor(R.color.btn_bg_press))
            } else {
                //普通章节 保持不变
                tvChapterItem.background =
                    ThemeUtils.resolveDrawable(context, android.R.attr.selectableItemBackground)
            }
            if (!item.tag.isNullOrEmpty() && !item.isVolume) {
                //卷名不显示tag(更新时间规则)
                tvTag.text = item.tag
                tvTag.visible()
            } else {
                tvTag.gone()
            }
            ivChecked.setImageResource(R.drawable.ic_check)
            ivChecked.visible(isDur)
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemChapterListBinding) {
        holder.itemView.setOnClickListener {
            getItem(holder.layoutPosition)?.let {
                callback.clickChapter(it, getItem(holder.layoutPosition + 1)?.url)
            }
        }
    }

}
