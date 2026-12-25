package com.farfarfun.funread.ui.book.changesource

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.widget.PopupMenu
import androidx.core.graphics.drawable.DrawableCompat
import androidx.core.view.isVisible
import androidx.core.os.bundleOf
import android.view.Menu
import android.widget.TextView
import androidx.appcompat.widget.SearchView
import androidx.appcompat.widget.Toolbar
import com.farfarfun.funread.ui.widget.anima.RefreshProgressBar
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.lib.theme.elevation
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import androidx.recyclerview.widget.DiffUtil
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.ui.widget.recycler.VerticalDivider
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.R
import com.farfarfun.funread.base.adapter.DiffRecyclerAdapter
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.databinding.ItemChangeSourceBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.invisible
import com.farfarfun.funread.utils.visible
import splitties.init.appCtx
import splitties.views.onLongClick


internal fun sourceLayout(chapter: Boolean) = if (chapter) R.layout.dialog_chapter_change_source else R.layout.dialog_book_change_source

class ChangeSourceAdapter(
    private val host: SourceDialog
) : DiffRecyclerAdapter<SearchBook, ItemChangeSourceBinding>(host.requireContext()) {

    fun attach(root: View) {
        val bar = root.findViewById<Toolbar>(R.id.tool_bar)
        bar.setBackgroundColor(host.primaryColor)
        bar.elevation = context.elevation
        fun title() {
            bar.title = host.heading
            if (!host.chapterMode) {
                bar.subtitle = host.viewModel.author
                bar.setNavigationIcon(androidx.appcompat.R.drawable.abc_ic_ab_back_material)
                bar.navigationIcon?.mutate()?.let {
                    DrawableCompat.setTint(it, context.getPrimaryTextColor(ColorUtils.isColorLight(host.primaryColor)))
                }
                bar.setNavigationContentDescription(androidx.appcompat.R.string.abc_action_bar_up_description)
                bar.setNavigationOnClickListener { host.command("close") }
            }
        }
        title()
        bar.inflateMenu(R.menu.change_source)
        val search = checkNotNull(bar.menu.findItem(R.id.menu_screen)).actionView as SearchView
        search.setOnCloseListener { title(); false }
        search.setOnSearchClickListener {
            bar.title = ""
            bar.subtitle = ""
            bar.navigationIcon = null
        }
        search.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
            override fun onQueryTextSubmit(query: String?) = false
            override fun onQueryTextChange(newText: String?): Boolean {
                host.viewModel.screen(newText)
                return false
            }
        })
        bar.setOnMenuItemClickListener { item ->
            val key = when (item.itemId) {
                R.id.menu_check_author -> "checkAuthor"
                R.id.menu_load_info -> "loadInfo"
                R.id.menu_load_toc -> "loadToc"
                R.id.menu_load_word_count -> "loadWords"
                R.id.menu_start_stop -> "startStop"
                R.id.menu_source_manage -> "manage"
                R.id.menu_refresh_list -> "refreshList"
                R.id.menu_close -> "close"
                else -> return@setOnMenuItemClickListener false
            }
            host.command(key)
            true
        }
        root.findViewById<View>(R.id.tv_dur).setOnClickListener { scroll("current") }
        root.findViewById<View>(R.id.iv_top).setOnClickListener { scroll("top") }
        root.findViewById<View>(R.id.iv_bottom).setOnClickListener { scroll("bottom") }
        updatePanel()
        val view = root.findViewById<RecyclerView>(R.id.recycler_view)
        view.addItemDecoration(VerticalDivider(context))
        view.adapter = this
        registerAdapterDataObserver(object : RecyclerView.AdapterDataObserver() {
            override fun onItemRangeInserted(positionStart: Int, itemCount: Int) {
                if (positionStart == 0) view.scrollToPosition(0)
            }

            override fun onItemRangeMoved(fromPosition: Int, toPosition: Int, itemCount: Int) {
                if (toPosition == 0) view.scrollToPosition(0)
            }
        })
    }

    fun updatePanel() {
        val root = host.view ?: return
        val bar = root.findViewById<Toolbar>(R.id.tool_bar)
        val menu = bar.menu
        root.findViewById<TextView>(R.id.tv_dur).text = host.progress
        root.findViewById<RefreshProgressBar>(R.id.refresh_progress_bar).isAutoLoading = host.searching
        checkNotNull(menu.findItem(R.id.menu_check_author)).isChecked = AppConfig.changeSourceCheckAuthor
        checkNotNull(menu.findItem(R.id.menu_load_info)).isChecked = AppConfig.changeSourceLoadInfo
        checkNotNull(menu.findItem(R.id.menu_load_toc)).isChecked = AppConfig.changeSourceLoadToc
        checkNotNull(menu.findItem(R.id.menu_load_word_count)).isChecked = AppConfig.changeSourceLoadWordCount
        checkNotNull(menu.findItem(R.id.menu_start_stop)).apply {
            setTitle(if (host.searching) R.string.stop else R.string.refresh)
            setIcon(if (host.searching) R.drawable.ic_stop_black_24dp else R.drawable.ic_refresh_black_24dp)
        }
        val selected = AppConfig.searchGroup.takeIf { it in host.groups }.orEmpty()
        val group = checkNotNull(menu.findItem(R.id.menu_group))
        group.title = host.getString(R.string.group) + if (selected.isEmpty() || host.chapterMode) "" else "($selected)"
        group.subMenu?.apply {
            removeGroup(R.id.source_group)
            for (name in listOf("") + host.groups) {
                val item = add(R.id.source_group, Menu.NONE, Menu.NONE, name.ifEmpty { host.getString(R.string.all_source) })
                item.isChecked = name == selected
                item.setOnMenuItemClickListener { host.command("group", name); true }
            }
            setGroupCheckable(R.id.source_group, true, true)
        }
        menu.applyTint(context)
    }

    private fun scroll(where: String) {
        val view = host.requireView().findViewById<RecyclerView>(R.id.recycler_view)
        when (where) {
            "top" -> view.scrollToPosition(0)
            "bottom" -> view.scrollToPosition(itemCount - 1)
            "current" -> {
                val index = getItems().indexOfFirst { it.bookUrl == host.oldBookUrl }
                if (index >= 0) (view.layoutManager as LinearLayoutManager)
                    .scrollToPositionWithOffset(index, 60.dpToPx())
            }
        }
    }

    fun refreshCurrent() {
        notifyItemRangeChanged(0, itemCount, bundleOf("upCurSource" to host.oldBookUrl))
    }


    override val diffItemCallback = object : DiffUtil.ItemCallback<SearchBook>() {
        override fun areItemsTheSame(oldItem: SearchBook, newItem: SearchBook): Boolean {
            return oldItem.bookUrl == newItem.bookUrl
        }

        override fun areContentsTheSame(oldItem: SearchBook, newItem: SearchBook): Boolean {
            return oldItem.originName == newItem.originName
                    && oldItem.getDisplayLastChapterTitle() == newItem.getDisplayLastChapterTitle()
                    && (host is ChangeChapterSourceDialog || (oldItem.chapterWordCountText == newItem.chapterWordCountText
                    && oldItem.respondTime == newItem.respondTime))
        }

    }

    override fun getViewBinding(parent: ViewGroup): ItemChangeSourceBinding {
        return ItemChangeSourceBinding.inflate(inflater, parent, false)
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemChangeSourceBinding,
        item: SearchBook,
        payloads: MutableList<Any>
    ) {
        binding.apply {
            if (payloads.isEmpty()) {
                tvOrigin.text = item.originName
                tvAuthor.text = item.author
                tvLast.text = item.getDisplayLastChapterTitle()
                tvCurrentChapterWordCount.text = item.chapterWordCountText
                tvRespondTime.text = context.getString(R.string.respondTime, item.respondTime)
                if (host.oldBookUrl == item.bookUrl) {
                    ivChecked.visible()
                } else {
                    ivChecked.invisible()
                }
            } else {
                for (i in payloads.indices) {
                    val bundle = payloads[i] as Bundle
                    bundle.keySet().forEach {
                        when (it) {
                            "name" -> tvOrigin.text = item.originName
                            "latest" -> tvLast.text = item.getDisplayLastChapterTitle()
                            "upCurSource" -> if (host.oldBookUrl == item.bookUrl) {
                                ivChecked.visible()
                            } else {
                                ivChecked.invisible()
                            }
                        }
                    }
                }
            }
            val score = host.getBookScore(item)
            if (score > 0) {
                binding.ivBad.gone()
                binding.ivGood.visible()
                DrawableCompat.setTint(
                    binding.ivGood.drawable,
                    appCtx.getCompatColor(R.color.md_red_A200)
                )
                DrawableCompat.setTint(
                    binding.ivBad.drawable,
                    appCtx.getCompatColor(R.color.md_blue_100)
                )
            } else if (score < 0) {
                binding.ivGood.gone()
                binding.ivBad.visible()
                DrawableCompat.setTint(
                    binding.ivGood.drawable,
                    appCtx.getCompatColor(R.color.md_red_100)
                )
                DrawableCompat.setTint(
                    binding.ivBad.drawable,
                    appCtx.getCompatColor(R.color.md_blue_A200)
                )
            } else {
                binding.ivGood.visible()
                binding.ivBad.visible()
                DrawableCompat.setTint(
                    binding.ivGood.drawable,
                    appCtx.getCompatColor(R.color.md_red_100)
                )
                DrawableCompat.setTint(
                    binding.ivBad.drawable,
                    appCtx.getCompatColor(R.color.md_blue_100)
                )
            }

            if (AppConfig.changeSourceLoadWordCount && !item.chapterWordCountText.isNullOrBlank()) {
                tvCurrentChapterWordCount.visible()
            } else {
                tvCurrentChapterWordCount.gone()
            }

            if (AppConfig.changeSourceLoadWordCount && item.respondTime >= 0) {
                tvRespondTime.visible()
            } else {
                tvRespondTime.gone()
            }
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemChangeSourceBinding) {
        binding.ivGood.setOnClickListener {
            if (binding.ivBad.isVisible) {
                DrawableCompat.setTint(
                    binding.ivGood.drawable,
                    appCtx.getCompatColor(R.color.md_red_A200)
                )
                binding.ivBad.gone()
                getItem(holder.layoutPosition)?.let {
                    host.setBookScore(it, 1)
                }
            } else {
                DrawableCompat.setTint(
                    binding.ivGood.drawable,
                    appCtx.getCompatColor(R.color.md_red_100)
                )
                binding.ivBad.visible()
                getItem(holder.layoutPosition)?.let {
                    host.setBookScore(it, 0)
                }
            }
        }
        binding.ivBad.setOnClickListener {
            if (binding.ivGood.isVisible) {
                DrawableCompat.setTint(
                    binding.ivBad.drawable,
                    appCtx.getCompatColor(R.color.md_blue_A200)
                )
                binding.ivGood.gone()
                getItem(holder.layoutPosition)?.let {
                    host.setBookScore(it, -1)
                }
            } else {
                DrawableCompat.setTint(
                    binding.ivBad.drawable,
                    appCtx.getCompatColor(R.color.md_blue_100)
                )
                binding.ivGood.visible()
                getItem(holder.layoutPosition)?.let {
                    host.setBookScore(it, 0)
                }
            }
        }
        holder.itemView.setOnClickListener {
            getItem(holder.layoutPosition)?.let {
                host.selectSource(it)
            }
        }
        holder.itemView.onLongClick {
            showMenu(holder.itemView, getItem(holder.layoutPosition))
        }
    }

    private fun showMenu(view: View, searchBook: SearchBook?) {
        searchBook ?: return
        val popupMenu = PopupMenu(context, view)
        popupMenu.inflate(R.menu.change_source_item)
        popupMenu.setOnMenuItemClickListener {
            when (it.itemId) {
                R.id.menu_top_source -> {
                    host.topSource(searchBook)
                }

                R.id.menu_bottom_source -> {
                    host.bottomSource(searchBook)
                }

                R.id.menu_edit_source -> {
                    host.editSource(searchBook)
                }

                R.id.menu_disable_source -> {
                    host.disableSource(searchBook)
                }

                R.id.menu_delete_source -> if (host is ChangeChapterSourceDialog) {
                    host.deleteSource(searchBook)
                    updateItems(0, itemCount, listOf<Int>())
                } else context.alert(R.string.draw) {
                    setMessage(context.getString(R.string.sure_del) + "\n" + searchBook.originName)
                    noButton()
                    yesButton {
                        host.deleteSource(searchBook)
                        updateItems(0, itemCount, listOf<Int>())
                    }
                }
            }
            true
        }
        popupMenu.show()
    }

}
