package com.farfarfun.funread.ui.book.manga

import android.annotation.SuppressLint
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.base.finishReader
import com.farfarfun.funread.api.mangaPageKey
import com.farfarfun.funread.api.MangaControls
import com.farfarfun.funread.api.MangaOption
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.Menu
import android.view.MenuItem
import android.view.WindowManager
import androidx.activity.viewModels
import android.app.Dialog
import androidx.lifecycle.lifecycleScope
import com.bumptech.glide.Glide
import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.databinding.ActivityMangaBinding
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
import com.farfarfun.funread.ui.book.read.MangaMenu
import com.farfarfun.funread.ui.book.read.ReadBookActivity.Companion.RESULT_DELETED
import com.farfarfun.funread.ui.book.toc.TocActivityResult
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.StartActivityContract
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.toggleSystemBar
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.launch
import java.text.DecimalFormat

class ReadMangaActivity : VMBaseActivity<ActivityMangaBinding, ReadMangaViewModel>(),
    ReadManga.Callback, ChangeBookSourceDialog.CallBack, MangaMenu.CallBack,
    MangaColorFilterDialog.Callback, MangaEpaperDialog.Callback {

    private lateinit var mMangaFooterConfig: MangaFooterConfig

    internal val controls = MangaControls()

    private val networkChangedListener by lazy {
        NetworkChangedListener(this)
    }

    private var justInitData: Boolean = false
    private var syncDialog: Dialog? = null
    private var resumed = false
    private var menuVisible = false
    //打开目录返回选择章节返回结果
    private val tocActivity = registerForActivityResult(TocActivityResult()) {
        val key = viewModel.tocBook
        viewModel.tocBook = null
        if (it != null && key != null && key == ReadManga.book?.bookUrl) {
            viewModel.openChapter(it.first, it.second)
        }
    }
    private val bookInfoActivity =
        registerForActivityResult(StartActivityContract(BookInfoActivity::class.java)) {
            val key = viewModel.infoBook
            viewModel.infoBook = null
            if (key == null || key != ReadManga.book?.bookUrl) return@registerForActivityResult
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
        val filter = GSON.fromJsonObject<MangaColorFilterConfig>(AppConfig.mangaColorFilter).getOrNull()
            ?: MangaColorFilterConfig()
        mangaStatus.bind(filter)
        upSystemUiVisibility(false)
        mMangaFooterConfig =
            GSON.fromJsonObject<MangaFooterConfig>(AppConfig.mangaFooterConfig).getOrNull()
                ?: MangaFooterConfig()
    }

    override fun observeLiveBus() {
        observeEvent<MangaFooterConfig>(EventBus.UP_MANGA_CONFIG) {
            mMangaFooterConfig = it
            upInfoBar(mangaStatus.current())
        }
    }

    internal fun pageChanged(item: BaseMangaPage) {
        if (ReadManga.mCallback !== this || !ReadManga.visiblePage(item)) return
        if (item is MangaPage) {
            binding.mangaMenu.upSeekBar(item.index, item.imageCount)
            upInfoBar(item)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        viewModel.tocBook = null
        viewModel.infoBook = null
        syncDialog?.dismiss()
        syncDialog = null
        viewModel.initData(intent)
    }

    override fun onPostCreate(savedInstanceState: Bundle?) {
        super.onPostCreate(savedInstanceState)
        viewModel.initData(intent)
        justInitData = true
    }

    override fun upContent() {
        lifecycleScope.launch {
            if (ReadManga.mCallback !== this@ReadMangaActivity) return@launch
            setTitle(ReadManga.book?.name)
            intent.putExtra("bookUrl", ReadManga.book?.bookUrl)
            val book = ReadManga.book
            val chapter = ReadManga.curMangaChapter
            val data = ReadManga.mangaContents
            val pos = data.pos
            val list = data.items
            val curFinish = data.curFinish
            val nextFinish = data.nextFinish
            mangaStatus.submitList(list) {
                if (book !== ReadManga.book || chapter !== ReadManga.curMangaChapter || isDestroyed) return@submitList
                if (loadingViewVisible && curFinish && chapter != null) {
                    upInfoBar(list.getOrNull(pos))
                    mangaStatus.loaded(pos)
                    ReadManga.saveRead()
                    updateMotion()
                    binding.mangaMenu.upSeekBar(
                        ReadManga.durChapterPos, chapter.imageCount
                    )
                }

                if (curFinish) mangaStatus.more(ReadManga.hasNextChapter, nextFinish)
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
        networkChangedListener.onNetworkChanged = {
            // 当网络是可用状态且无需初始化时同步进度（初始化中已有同步进度逻辑）
            lifecycleScope.launch {
                if (resumed && ReadManga.mCallback === this@ReadMangaActivity &&
                    AppConfig.syncBookProgressPlus && NetworkUtils.isAvailable() && ReadManga.inBookshelf) {
                    if (!justInitData) ReadManga.syncProgress({ progress -> sureNewProgress(progress) })
                    justInitData = false
                }
            }
        }
        resumed = true
        networkChangedListener.register()
        updateMotion()
    }

    override fun onPause() {
        super.onPause()
        if (ReadManga.mCallback === this && ReadManga.inBookshelf) {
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
        if (ReadManga.mCallback === this) ReadManga.cancelPreDownloadTask()
        networkChangedListener.unRegister()
        resumed = false
        justInitData = false
        updateMotion()
    }

    override fun loadFail(msg: String, retry: Boolean) {
        lifecycleScope.launch {
            if (loadingViewVisible) {
                mangaStatus.failed(msg, retry)
            } else {
                mangaStatus.moreFailed()
            }
        }
    }

    override fun onDestroy() {
        syncDialog?.dismiss()
        if (::mangaStatus.isInitialized) mangaStatus.release()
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
            mangaStatus.startMore()
        }
    }

    override val oldBook: Book?
        get() = ReadManga.book

    override fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        if (book.isImage) {
            viewModel.changeTo(book, toc)
        } else {
            toastOnUi("所选择的源不是漫画源")
        }
    }

    override fun updateColorFilter(config: MangaColorFilterConfig) {
        mangaStatus.setColor(config)
        updateWindowBrightness(config.l)
    }

    @SuppressLint("StringFormatMatches")
    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        binding.mangaMenu.prepareToolbar(menu)
        updateMotion()
        return super.onCompatCreateOptionsMenu(menu)
    }

    /**
     * 菜单
     */
    @SuppressLint("StringFormatMatches", "NotifyDataSetChanged")
    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        runMangaCommand(item.itemId)
        return super.onCompatOptionsItemSelected(item)
    }

    internal fun runMangaCommand(id: Int) {
        if (!controls.visible(id)) return
        when (controls.toggle(id)) {
            MangaOption.NoScale -> mangaStatus.setDisableMangaScale(AppConfig.disableMangaScale)
            MangaOption.NoClick -> mangaStatus.setDisableClickScroll(AppConfig.disableClickScroll)
            MangaOption.Horizontal -> {
                mangaStatus.setHorizontalScroll(AppConfig.enableMangaHorizontalScroll)
                updateMotion()
            }
            MangaOption.HideTitle -> ReadManga.loadContent()
            MangaOption.Ink, MangaOption.Gray -> mangaStatus.applyFilter()
            MangaOption.Page, MangaOption.Scroll, MangaOption.NoSnap, MangaOption.NoAnimation -> updateMotion()
            null -> openMangaCommand(id)
        }
        binding.mangaMenu.refresh()
    }

    private fun openMangaCommand(id: Int) {
        when (id) {
            R.id.menu_change_source -> {
                binding.mangaMenu.runMenuOut()
                ReadManga.book?.let {
                    showDialogFragment(ChangeBookSourceDialog(it.name, it.author))
                }
            }

            R.id.menu_catalog -> {
                ReadManga.book?.let {
                    viewModel.tocBook = it.bookUrl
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
                    controls.prefetch
                ) {
                    controls.prefetch = it
                    mangaStatus.setPreloadCount(controls.prefetch)
                    binding.mangaMenu.refresh()
                }
            }

            R.id.menu_manga_auto_page_speed -> {
                showNumberPickerDialog(
                    1, getString(R.string.setting_manga_auto_page_speed),
                    controls.speed
                ) {
                    controls.speed = it
                    updateMotion()
                }
            }

            R.id.menu_manga_footer_config -> {
                showDialogFragment(MangaFooterSettingDialog())
            }

            R.id.menu_manga_color_filter -> {
                binding.mangaMenu.runMenuOut()
                showDialogFragment(MangaColorFilterDialog())
            }

            R.id.menu_epaper_manga_setting -> {
                showDialogFragment(MangaEpaperDialog())
            }
        }
    }

    override fun openBookInfoActivity() {
        ReadManga.book?.let {
            viewModel.infoBook = it.bookUrl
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

    private fun updateMotion() {
        if (!::mangaStatus.isInitialized) return
        val state = controls.motion(resumed, menuVisible, loadingViewVisible)
        binding.mangaMenu.refresh()
        mangaStatus.motion(state)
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

    @SuppressLint("StringFormatMatches")
    internal fun mangaTitle(id: Int) = when (id) {
        R.id.menu_pre_manga_number -> getString(R.string.pre_download_m, controls.prefetch)
        R.id.menu_manga_auto_page_speed -> getString(R.string.manga_auto_page_speed, controls.speed)
        else -> null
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
        mangaStatus.scrollPageTo(1)
    }

    private fun scrollToPrev() {
        mangaStatus.scrollPageTo(-1)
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
        val item = mangaStatus.seek(ReadManga.durChapterIndex, index) ?: return
        pageChanged(item)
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
        mangaStatus.applyFilter(value)
    }
}
