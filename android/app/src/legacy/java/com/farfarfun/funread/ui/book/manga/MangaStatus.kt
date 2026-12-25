package com.farfarfun.funread.ui.book.manga

import android.view.animation.LinearInterpolator
import com.bumptech.glide.Glide
import com.bumptech.glide.integration.recyclerview.RecyclerViewPreloader
import com.farfarfun.funread.utils.findCenterViewPosition
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.PagerSnapHelper
import com.bumptech.glide.request.target.Target.SIZE_ORIGINAL
import com.bumptech.glide.util.FixedPreloadSizeProvider
import com.farfarfun.funread.databinding.ViewLoadMoreBinding
import com.farfarfun.funread.ui.book.manga.recyclerview.MangaAdapter
import com.farfarfun.funread.ui.book.manga.recyclerview.MangaLayoutManager
import com.farfarfun.funread.ui.book.manga.recyclerview.ScrollTimer
import com.farfarfun.funread.ui.widget.recycler.LoadMoreView
import com.farfarfun.funread.utils.canScroll
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.MangaMotion
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterConfig
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.visible
import com.farfarfun.funread.utils.gone
import androidx.core.view.isVisible
import com.farfarfun.funread.databinding.ActivityMangaBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig

internal class MangaStatus(
    private val host: ReadMangaActivity, private val binding: ActivityMangaBinding
) : ScrollTimer.ScrollCallback {
    companion object {
        fun attach(host: ReadMangaActivity, binding: ActivityMangaBinding) = MangaStatus(host, binding)
    }

    val loading get() = binding.flLoading.isVisible

    init {
        binding.pbLoading.isVisible = !AppConfig.isEInkMode
        binding.tvRetry.setOnClickListener {
            showLoading()
            ReadManga.loadOrUpContent()
        }
    }

    fun showLoading() {
        binding.flLoading.isVisible = true
        binding.llLoading.isVisible = true
        binding.llRetry.isVisible = false
    }

    fun failed(message: String, retry: Boolean) {
        binding.llLoading.isVisible = false
        binding.llRetry.isVisible = true
        binding.tvRetry.isVisible = retry
        binding.tvMsg.text = message
    }

    fun loaded(pos: Int) {
        mLayoutManager.scrollToPositionWithOffset(pos, 0)
        loadMoreView.visible()
        binding.flLoading.isVisible = false
    }

    fun footer(config: MangaFooterConfig, label: String) {
        binding.infobar.isVisible = !config.hideFooter
        binding.infobar.textInfoAlignment = config.footerOrientation
        binding.infobar.update(label)
    }
    private val mLayoutManager by lazy {
        MangaLayoutManager(host)
    }
    private val mAdapter: MangaAdapter by lazy {
        MangaAdapter(host)
    }

    private val mSizeProvider by lazy {
        FixedPreloadSizeProvider<Any>(host.resources.displayMetrics.widthPixels, SIZE_ORIGINAL)
    }

    private val mPagerSnapHelper: PagerSnapHelper by lazy {
        PagerSnapHelper()
    }

    private var mRecyclerViewPreloader: RecyclerViewPreloader<Any>? = null

    private val mScrollTimer by lazy { ScrollTimer(this, binding.recyclerView, host.lifecycleScope) }
    private val mLinearInterpolator by lazy {
        LinearInterpolator()
    }

    private val loadMoreView by lazy {
        LoadMoreView(host).apply {
            setBackgroundColor(host.getCompatColor(R.color.book_ant_10))
            setLoadingColor(R.color.white)
            setLoadingTextColor(R.color.white)
        }
    }

    fun bind(mangaColorFilter: MangaColorFilterConfig) {
        mAdapter.addFooterView {
            ViewLoadMoreBinding.bind(loadMoreView)
        }
        loadMoreView.setOnClickListener {
            if (!loadMoreView.isLoading && ReadManga.hasNextChapter) {
                loadMoreView.startLoad()
                ReadManga.loadOrUpContent()
            }
        }
        loadMoreView.gone()
        mAdapter.run {
            setMangaImageColorFilter(mangaColorFilter)
            applyFilter()
        }
        setHorizontalScroll(AppConfig.enableMangaHorizontalScroll)
        binding.recyclerView.run {
            adapter = mAdapter
            itemAnimator = null
            layoutManager = mLayoutManager
            setHasFixedSize(true)
            setDisableClickScroll(AppConfig.disableClickScroll)
            setDisableMangaScale(AppConfig.disableMangaScale)
            setPreloadCount(AppConfig.mangaPreDownloadNum)
            setPreScrollListener { _, _, _, position ->
                if (mAdapter.isNotEmpty()) {
                    (mAdapter.getItem(position) as? BaseMangaPage)?.let(host::pageChanged)
                }
            }
        }
        binding.webtoonFrame.run {
            onTouchMiddle {
                if (!binding.mangaMenu.isVisible && !loading) {
                    binding.mangaMenu.runMenuIn()
                }
            }
            onNextPage {
                scrollPageTo(1)
            }
            onPrevPage {
                scrollPageTo(-1)
            }
        }
    }

    fun setPreloadCount(maxPreload: Int) {
        if (mRecyclerViewPreloader != null) {
            binding.recyclerView.removeOnScrollListener(mRecyclerViewPreloader!!)
        }
        mRecyclerViewPreloader = RecyclerViewPreloader(
            Glide.with(host), mAdapter, mSizeProvider, maxPreload
        )
        binding.recyclerView.addOnScrollListener(mRecyclerViewPreloader!!)
    }

    fun setHorizontalScroll(enable: Boolean) {
        val changed = mAdapter.isHorizontal != enable
        mAdapter.isHorizontal = enable
        mLayoutManager.orientation = if (enable) LinearLayoutManager.HORIZONTAL else LinearLayoutManager.VERTICAL
        if (changed) mAdapter.notifyDataSetChanged()
    }

    fun setDisableMangaScale(disable: Boolean) {
        binding.webtoonFrame.disableMangaScale = disable
        binding.recyclerView.disableMangaScale = disable
        if (disable) {
            binding.recyclerView.resetZoom()
        }
    }

    fun setDisableClickScroll(disable: Boolean) {
        binding.webtoonFrame.disabledClickScroll = disable
    }

    override fun scrollBy(millis: Int) {
        if (!binding.recyclerView.canScroll(1)) {
            return
        }
        binding.recyclerView.smoothScrollBy(10000, 10000, mLinearInterpolator, millis)
    }

    override fun scrollPage() {
        scrollPageTo(1)
    }

    fun scrollPageTo(direction: Int) {
        if (!binding.recyclerView.canScroll(direction)) {
            return
        }
        var dx = 0
        var dy = 0
        if (AppConfig.enableMangaHorizontalScroll) {
            dx = binding.recyclerView.run {
                width - paddingStart - paddingEnd
            }
        } else {
            dy = binding.recyclerView.run {
                height - paddingTop - paddingBottom
            }
        }
        dx *= direction
        dy *= direction
        if (AppConfig.disableMangaPageAnim) {
            binding.recyclerView.scrollBy(dx, dy)
        } else {
            binding.recyclerView.smoothScrollBy(dx, dy)
        }
    }

    fun motion(state: MangaMotion) {
        if (!state.snap) mPagerSnapHelper.attachToRecyclerView(null)
        mScrollTimer.applyMotion(state)
        if (state.snap) mPagerSnapHelper.attachToRecyclerView(binding.recyclerView)
    }

    fun submitList(list: List<BaseMangaPage>, done: Runnable) = mAdapter.submitList(list, done)
    fun current() = mAdapter.getItem(binding.recyclerView.findCenterViewPosition())
    fun setColor(config: MangaColorFilterConfig) = mAdapter.setMangaImageColorFilter(config)
    fun applyFilter(value: Int = AppConfig.mangaEInkThreshold) = mAdapter.applyFilter(value)
    fun startMore() = loadMoreView.startLoad()
    fun moreFailed() = loadMoreView.error(null, "加载失败，点击重试")
    fun more(hasNext: Boolean, loaded: Boolean) {
        when {
            !hasNext -> loadMoreView.noMore("暂无章节了！")
            loaded -> loadMoreView.stopLoad()
            else -> startMore()
        }
    }

    fun seek(chapter: Int, page: Int): MangaPage? {
        val index = mAdapter.getItems().indexOfFirst {
            it is MangaPage && it.chapterIndex == chapter && it.index == page
        }
        val item = mAdapter.getItem(index) as? MangaPage ?: return null
        mLayoutManager.scrollToPositionWithOffset(index, 0)
        return item
    }

    fun release() {
        binding.recyclerView.adapter = null
    }
}
