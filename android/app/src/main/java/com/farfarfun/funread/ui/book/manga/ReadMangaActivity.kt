package com.farfarfun.funread.ui.book.manga

import android.annotation.SuppressLint
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.base.finishReader
import com.farfarfun.funread.api.mangaPageKey
import com.farfarfun.funread.api.mangaMotion
import com.farfarfun.funread.api.MangaAuto
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.Menu
import android.view.MenuItem
import android.view.WindowManager
import android.view.animation.LinearInterpolator
import androidx.activity.viewModels
import android.app.Dialog
import androidx.core.view.isVisible
import androidx.lifecycle.lifecycleScope
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.PagerSnapHelper
import com.bumptech.glide.Glide
import com.bumptech.glide.integration.recyclerview.RecyclerViewPreloader
import com.bumptech.glide.request.target.Target.SIZE_ORIGINAL
import com.bumptech.glide.util.FixedPreloadSizeProvider
import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.databinding.ActivityMangaBinding
import com.farfarfun.funread.databinding.ViewLoadMoreBinding
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.storage.Backup
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.receiver.NetworkChangedListener
import com.farfarfun.funread.ui.book.changesource.ChangeBookSourceDialog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterConfig
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterDialog
import com.farfarfun.funread.ui.book.manga.config.MangaEpaperDialog
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.manga.config.MangaFooterSettingDialog
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.ui.book.manga.recyclerview.MangaAdapter
import com.farfarfun.funread.ui.book.manga.recyclerview.MangaLayoutManager
import com.farfarfun.funread.ui.book.manga.recyclerview.ScrollTimer
import com.farfarfun.funread.ui.book.read.MangaMenu
import com.farfarfun.funread.ui.book.read.ReadBookActivity.Companion.RESULT_DELETED
import com.farfarfun.funread.ui.book.toc.TocActivityResult
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.ui.widget.recycler.LoadMoreView
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.StartActivityContract
import com.farfarfun.funread.utils.canScroll
import com.farfarfun.funread.utils.fastBinarySearch
import com.farfarfun.funread.utils.findCenterViewPosition
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.toggleSystemBar
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import kotlinx.coroutines.launch
import java.text.DecimalFormat

class ReadMangaActivity : VMBaseActivity<ActivityMangaBinding, ReadMangaViewModel>(),
    ReadManga.Callback, ChangeBookSourceDialog.CallBack, MangaMenu.CallBack,
    MangaColorFilterDialog.Callback, ScrollTimer.ScrollCallback, MangaEpaperDialog.Callback {

    private val mLayoutManager by lazy {
        MangaLayoutManager(this)
    }
    private val mAdapter: MangaAdapter by lazy {
        MangaAdapter(this)
    }

    private val mSizeProvider by lazy {
        FixedPreloadSizeProvider<Any>(resources.displayMetrics.widthPixels, SIZE_ORIGINAL)
    }

    private val mPagerSnapHelper: PagerSnapHelper by lazy {
        PagerSnapHelper()
    }

    private lateinit var mMangaFooterConfig: MangaFooterConfig

    private var mMenu: Menu? = null

    private var mRecyclerViewPreloader: RecyclerViewPreloader<Any>? = null

    private val networkChangedListener by lazy {
        NetworkChangedListener(this)
    }

    private var justInitData: Boolean = false
    private var syncDialog: Dialog? = null
    private val mScrollTimer by lazy { ScrollTimer(this, binding.recyclerView, lifecycleScope) }
    private var auto = MangaAuto.Off
    private var resumed = false
    private var menuVisible = false
    private val mLinearInterpolator by lazy {
        LinearInterpolator()
    }

    private val loadMoreView by lazy {
        LoadMoreView(this).apply {
            setBackgroundColor(getCompatColor(R.color.book_ant_10))
            setLoadingColor(R.color.white)
            setLoadingTextColor(R.color.white)
        }
    }

    //打开目录返回选择章节返回结果
    private val tocActivity = registerForActivityResult(TocActivityResult()) {
        it?.let {
            viewModel.openChapter(it.first, it.second)
        }
    }
    private val bookInfoActivity =
        registerForActivityResult(StartActivityContract(BookInfoActivity::class.java)) {
            if (it.resultCode == RESULT_OK) {
                setResult(RESULT_DELETED)
                super.finish()
            } else {
                ReadManga.loadOrUpContent()
            }
        }
    override val binding by viewBinding(ActivityMangaBinding::inflate)
    override val viewModel by viewModels<ReadMangaViewModel>()
    private lateinit var mangaStatus: MangaStatus
    private val loadingViewVisible get() = mangaStatus.loading
    private val df by lazy {
        DecimalFormat("0.0%")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        upLayoutInDisplayCutoutMode()
        super.onCreate(savedInstanceState)
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        mangaStatus = MangaStatus.attach(this, binding)
        ReadManga.register(this)
        initRecyclerView()
        upSystemUiVisibility(false)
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
        mMangaFooterConfig =
            GSON.fromJsonObject<MangaFooterConfig>(AppConfig.mangaFooterConfig).getOrNull()
                ?: MangaFooterConfig()
    }

    override fun observeLiveBus() {
        observeEvent<MangaFooterConfig>(EventBus.UP_MANGA_CONFIG) {
            mMangaFooterConfig = it
            val item = mAdapter.getItem(binding.recyclerView.findCenterViewPosition())
            upInfoBar(item)
        }
    }

    private fun initRecyclerView() {
        val mangaColorFilter =
            GSON.fromJsonObject<MangaColorFilterConfig>(AppConfig.mangaColorFilter).getOrNull()
                ?: MangaColorFilterConfig()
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
            setRecyclerViewPreloader(AppConfig.mangaPreDownloadNum)
            setPreScrollListener { _, _, _, position ->
                if (mAdapter.isNotEmpty()) {
                    val item = mAdapter.getItem(position)
                    if (item is BaseMangaPage) {
                        if (ReadManga.durChapterIndex < item.chapterIndex) {
                            ReadManga.moveToNextChapter()
                        } else if (ReadManga.durChapterIndex > item.chapterIndex) {
                            ReadManga.moveToPrevChapter()
                        } else {
                            ReadManga.durChapterPos = item.index
                            ReadManga.curPageChanged()
                        }
                        if (item is MangaPage) {
                            binding.mangaMenu.upSeekBar(item.index, item.imageCount)
                            upInfoBar(item)
                        }
                    }
                }
            }
        }
        binding.webtoonFrame.run {
            onTouchMiddle {
                if (!binding.mangaMenu.isVisible && !loadingViewVisible) {
                    binding.mangaMenu.runMenuIn()
                }
            }
            onNextPage {
                scrollToNext()
            }
            onPrevPage {
                scrollToPrev()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        viewModel.initData(intent)
    }

    override fun onPostCreate(savedInstanceState: Bundle?) {
        super.onPostCreate(savedInstanceState)
        viewModel.initData(intent)
        justInitData = true
    }

    override fun upContent() {
        lifecycleScope.launch {
            setTitle(ReadManga.book?.name)
            val book = ReadManga.book
            val chapter = ReadManga.curMangaChapter
            val data = ReadManga.mangaContents
            val pos = data.pos
            val list = data.items
            val curFinish = data.curFinish
            val nextFinish = data.nextFinish
            mAdapter.submitList(list) {
                if (book !== ReadManga.book || chapter !== ReadManga.curMangaChapter || isDestroyed) return@submitList
                if (loadingViewVisible && curFinish && chapter != null) {
                    upInfoBar(list[pos])
                    mLayoutManager.scrollToPositionWithOffset(pos, 0)
                    mangaStatus.loaded()
                    updateMotion()
                    loadMoreView.visible()
                    binding.mangaMenu.upSeekBar(
                        ReadManga.durChapterPos, chapter.imageCount
                    )
                }

                if (curFinish) {
                    if (!ReadManga.hasNextChapter) {
                        loadMoreView.noMore("暂无章节了！")
                    } else if (nextFinish) {
                        loadMoreView.stopLoad()
                    } else {
                        loadMoreView.startLoad()
                    }
                }
            }
        }
    }

    private fun upInfoBar(page: Any?) {
        if (page !is MangaPage) {
            return
        }
        mangaStatus.footer(mMangaFooterConfig, page.footer(
            mMangaFooterConfig, df, getString(R.string.manga_check_page_number),
            getString(R.string.manga_check_chapter), getString(R.string.manga_check_progress)
        ))
    }

    override fun onResume() {
        super.onResume()
        networkChangedListener.register()
        networkChangedListener.onNetworkChanged = {
            // 当网络是可用状态且无需初始化时同步进度（初始化中已有同步进度逻辑）
            if (AppConfig.syncBookProgressPlus && NetworkUtils.isAvailable() && !justInitData && ReadManga.inBookshelf) {
                ReadManga.syncProgress({ progress -> sureNewProgress(progress) })
            }
        }
        resumed = true
        updateMotion()
    }

    override fun onPause() {
        super.onPause()
        if (ReadManga.inBookshelf) {
            ReadManga.saveRead()
            if (!BuildConfig.DEBUG) {
                if (AppConfig.syncBookProgressPlus) {
                    ReadManga.syncProgress()
                } else {
                    ReadManga.uploadProgress()
                }
            }
        }
        if (!BuildConfig.DEBUG) {
            Backup.autoBack(this)
        }
        ReadManga.cancelPreDownloadTask()
        networkChangedListener.unRegister()
        resumed = false
        updateMotion()
    }

    override fun loadFail(msg: String, retry: Boolean) {
        lifecycleScope.launch {
            if (loadingViewVisible) {
                mangaStatus.failed(msg, retry)
            } else {
                loadMoreView.error(null, "加载失败，点击重试")
            }
        }
    }

    override fun onDestroy() {
        binding.recyclerView.adapter = null
        ReadManga.unregister(this)
        super.onDestroy()
    }

    override fun onLowMemory() {
        super.onLowMemory()
        Glide.get(this).clearMemory()
    }

    override fun sureNewProgress(progress: BookProgress) {
        syncDialog?.dismiss()
        val book = ReadManga.book
        syncDialog = readerConfirmation(R.string.get_book_progress, getString(R.string.cloud_progress_exceeds_current)) { answer ->
            if (answer == true && book != null && ReadManga.book === book) ReadManga.setProgress(progress)
        }
    }

    private fun startLoading() {
        mangaStatus.showLoading()
        updateMotion()
    }

    override fun showLoading() {
        lifecycleScope.launch {
            startLoading()
        }
    }

    override fun startLoad() {
        lifecycleScope.launch {
            loadMoreView.startLoad()
        }
    }

    override fun scrollBy(millis: Int) {
        if (!binding.recyclerView.canScroll(1)) {
            return
        }
        binding.recyclerView.smoothScrollBy(10000, 10000, mLinearInterpolator, millis)
    }

    override fun scrollPage() {
        scrollToNext()
    }

    override val oldBook: Book?
        get() = ReadManga.book

    override fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        if (book.isImage) {
            startLoading()
            viewModel.changeTo(book, toc)
        } else {
            toastOnUi("所选择的源不是漫画源")
        }
    }

    override fun updateColorFilter(config: MangaColorFilterConfig) {
        mAdapter.setMangaImageColorFilter(config)
        updateWindowBrightness(config.l)
    }

    @SuppressLint("StringFormatMatches")
    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.book_manga, menu)
        upMenu(menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    /**
     * 菜单
     */
    @SuppressLint("StringFormatMatches", "NotifyDataSetChanged")
    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_change_source -> {
                binding.mangaMenu.runMenuOut()
                ReadManga.book?.let {
                    showDialogFragment(ChangeBookSourceDialog(it.name, it.author))
                }
            }

            R.id.menu_catalog -> {
                ReadManga.book?.let {
                    tocActivity.launch(it.bookUrl)
                }
            }

            R.id.menu_refresh -> {
                startLoading()
                ReadManga.book?.let {
                    viewModel.refreshContentDur(it)
                }
            }

            R.id.menu_pre_manga_number -> {
                showNumberPickerDialog(
                    0,
                    getString(R.string.pre_download),
                    AppConfig.mangaPreDownloadNum
                ) {
                    AppConfig.mangaPreDownloadNum = it
                    item.title = getString(R.string.pre_download_m, it)
                    setRecyclerViewPreloader(it)
                    binding.mangaMenu.refresh()
                }
            }

            R.id.menu_disable_manga_scale -> {
                item.isChecked = !item.isChecked
                AppConfig.disableMangaScale = item.isChecked
                setDisableMangaScale(item.isChecked)
            }

            R.id.menu_disable_click_scroll -> {
                item.isChecked = !item.isChecked
                AppConfig.disableClickScroll = item.isChecked
                setDisableClickScroll(item.isChecked)
            }

            R.id.menu_enable_auto_page -> toggleAuto(MangaAuto.Page)
            R.id.menu_enable_auto_scroll -> toggleAuto(MangaAuto.Scroll)

            R.id.menu_manga_auto_page_speed -> {
                showNumberPickerDialog(
                    1, getString(R.string.setting_manga_auto_page_speed),
                    AppConfig.mangaAutoPageSpeed
                ) {
                    AppConfig.mangaAutoPageSpeed = it
                    item.title = getString(R.string.manga_auto_page_speed, it)
                    updateMotion()
                    binding.mangaMenu.refresh()
                }
            }

            R.id.menu_manga_footer_config -> {
                showDialogFragment(MangaFooterSettingDialog())
            }

            R.id.menu_enable_horizontal_scroll -> {
                item.isChecked = !item.isChecked
                AppConfig.enableMangaHorizontalScroll = item.isChecked
                setHorizontalScroll(item.isChecked)
                updateMotion()
                mAdapter.notifyDataSetChanged()
            }

            R.id.menu_manga_color_filter -> {
                binding.mangaMenu.runMenuOut()
                showDialogFragment(MangaColorFilterDialog())
            }

            R.id.menu_hide_manga_title -> {
                item.isChecked = !item.isChecked
                AppConfig.hideMangaTitle = item.isChecked
                ReadManga.loadContent()
            }

            R.id.menu_epaper_manga -> {
                item.isChecked = !item.isChecked
                AppConfig.enableMangaEInk = item.isChecked
                mMenu?.findItem(R.id.menu_gray_manga)?.isChecked = false
                AppConfig.enableMangaGray = false
                mMenu?.findItem(R.id.menu_epaper_manga_setting)?.isVisible = item.isChecked
                mAdapter.applyFilter()
            }

            R.id.menu_epaper_manga_setting -> {
                showDialogFragment(MangaEpaperDialog())
            }

            R.id.menu_disable_horizontal_page_snap -> {
                item.isChecked = !item.isChecked
                AppConfig.disableHorizontalPageSnap = item.isChecked
                updateMotion()
            }

            R.id.menu_disable_manga_page_anim -> {
                item.isChecked = !item.isChecked
                AppConfig.disableMangaPageAnim = item.isChecked
                updateMotion()
            }

            R.id.menu_gray_manga -> {
                item.isChecked = !item.isChecked
                AppConfig.enableMangaGray = item.isChecked
                mMenu?.findItem(R.id.menu_epaper_manga)?.isChecked = false
                AppConfig.enableMangaEInk = false
                mMenu?.findItem(R.id.menu_epaper_manga_setting)?.isVisible = false
                mAdapter.applyFilter()
            }
        }
        return super.onCompatOptionsItemSelected(item)
    }

    override fun openBookInfoActivity() {
        ReadManga.book?.let {
            bookInfoActivity.launch {
                putExtra("name", it.name)
                putExtra("author", it.author)
            }
        }
    }

    override fun upSystemUiVisibility(menuIsVisible: Boolean) {
        toggleSystemBar(menuIsVisible)
        menuVisible = menuIsVisible
        updateMotion()
    }

    private fun toggleAuto(mode: MangaAuto) {
        auto = if (auto == mode) MangaAuto.Off else mode
        updateMotion()
    }

    private fun updateMotion() {
        if (!::mangaStatus.isInitialized) return
        val state = mangaMotion(auto, resumed, menuVisible, loadingViewVisible,
            AppConfig.enableMangaHorizontalScroll, AppConfig.disableMangaPageAnim,
            AppConfig.disableHorizontalPageSnap, AppConfig.mangaAutoPageSpeed)
        mMenu?.run {
            findItem(R.id.menu_enable_auto_page).isChecked = auto == MangaAuto.Page
            findItem(R.id.menu_enable_auto_scroll).isChecked = auto == MangaAuto.Scroll
            findItem(R.id.menu_manga_auto_page_speed).isVisible = auto != MangaAuto.Off
            findItem(R.id.menu_disable_horizontal_page_snap).apply {
                isVisible = state.snapOption
                isChecked = AppConfig.disableHorizontalPageSnap
            }
        }
        if (!state.snap) mPagerSnapHelper.attachToRecyclerView(null)
        mScrollTimer.applyMotion(state)
        if (state.snap) mPagerSnapHelper.attachToRecyclerView(binding.recyclerView)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val keyCode = event.keyCode
        val action = event.action
        val isDown = action == 0

        if (keyCode == KeyEvent.KEYCODE_MENU) {
            if (isDown && !binding.mangaMenu.canShowMenu) {
                binding.mangaMenu.runMenuIn()
                return true
            }
            if (!isDown && !binding.mangaMenu.canShowMenu) {
                binding.mangaMenu.canShowMenu = true
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun setRecyclerViewPreloader(maxPreload: Int) {
        if (mRecyclerViewPreloader != null) {
            binding.recyclerView.removeOnScrollListener(mRecyclerViewPreloader!!)
        }
        mRecyclerViewPreloader = RecyclerViewPreloader(
            Glide.with(this), mAdapter, mSizeProvider, maxPreload
        )
        binding.recyclerView.addOnScrollListener(mRecyclerViewPreloader!!)
    }

    private fun setHorizontalScroll(enable: Boolean) {
        mAdapter.isHorizontal = enable
        mLayoutManager.orientation = if (enable) LinearLayoutManager.HORIZONTAL else LinearLayoutManager.VERTICAL
    }

    @SuppressLint("StringFormatMatches")
    private fun upMenu(menu: Menu) {
        this.mMenu = menu
        menu.findItem(R.id.menu_pre_manga_number).title =
            getString(R.string.pre_download_m, AppConfig.mangaPreDownloadNum)
        menu.findItem(R.id.menu_disable_manga_scale).isChecked = AppConfig.disableMangaScale
        menu.findItem(R.id.menu_disable_click_scroll).isChecked = AppConfig.disableClickScroll
        menu.findItem(R.id.menu_manga_auto_page_speed).title =
            getString(R.string.manga_auto_page_speed, AppConfig.mangaAutoPageSpeed)
        menu.findItem(R.id.menu_enable_horizontal_scroll).isChecked =
            AppConfig.enableMangaHorizontalScroll
        menu.findItem(R.id.menu_epaper_manga).isChecked = AppConfig.enableMangaEInk
        menu.findItem(R.id.menu_epaper_manga_setting).isVisible = AppConfig.enableMangaEInk
        menu.findItem(R.id.menu_hide_manga_title).isChecked = AppConfig.hideMangaTitle
        updateMotion()
        menu.findItem(R.id.menu_disable_manga_page_anim).isChecked = AppConfig.disableMangaPageAnim
        menu.findItem(R.id.menu_gray_manga).isChecked = AppConfig.enableMangaGray
    }

    private fun setDisableMangaScale(disable: Boolean) {
        binding.webtoonFrame.disableMangaScale = disable
        binding.recyclerView.disableMangaScale = disable
        if (disable) {
            binding.recyclerView.resetZoom()
        }
    }

    private fun setDisableClickScroll(disable: Boolean) {
        binding.webtoonFrame.disabledClickScroll = disable
    }

    private fun upLayoutInDisplayCutoutMode() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    private fun scrollToNext() {
        scrollPageTo(1)
    }

    private fun scrollToPrev() {
        scrollPageTo(-1)
    }

    private fun scrollPageTo(direction: Int) {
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

    private fun showNumberPickerDialog(
        min: Int,
        title: String,
        initValue: Int,
        callback: (Int) -> Unit,
    ) {
        NumberPickerDialog(this)
            .setTitle(title)
            .setMaxValue(9999)
            .setMinValue(min)
            .setValue(initValue)
            .show {
                callback.invoke(it)
            }
    }

    override fun finish() {
        finishReader(ReadManga::book, ReadManga::inBookshelf, viewModel::removeFromBookshelf) { super.finish() }
    }

    fun updateWindowBrightness(brightness: Int) {
        val layoutParams = window.attributes
        val normalizedBrightness = brightness.toFloat() / 255.0f
        layoutParams.screenBrightness = normalizedBrightness.coerceIn(0f, 1f)
        window.attributes = layoutParams
        // 强制刷新屏幕
        window.decorView.postInvalidate()
    }

    override fun skipToPage(index: Int) {
        val durChapterIndex = ReadManga.durChapterIndex
        val itemPos = mAdapter.getItems().fastBinarySearch {
            val chapterIndex: Int
            val pageIndex: Int
            if (it is BaseMangaPage) {
                chapterIndex = it.chapterIndex
                pageIndex = it.index
            } else {
                error("unknown item type")
            }
            val delta = chapterIndex - durChapterIndex
            if (delta != 0) {
                delta
            } else {
                pageIndex - index
            }
        }
        if (itemPos > -1) {
            mLayoutManager.scrollToPositionWithOffset(itemPos, 0)
            upInfoBar(mAdapter.getItem(itemPos))
            ReadManga.durChapterPos = index
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        when (mangaPageKey(keyCode)) {
            -1 -> scrollToPrev()
            1 -> scrollToNext()
            else -> return super.onKeyDown(keyCode, event)
        }
        return true
    }

    override fun updateEepaper(value: Int) {
        mAdapter.applyFilter(value)
    }
}
