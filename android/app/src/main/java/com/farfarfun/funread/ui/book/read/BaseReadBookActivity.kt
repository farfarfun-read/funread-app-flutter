package com.farfarfun.funread.ui.book.read

import com.farfarfun.funread.api.saveReaderOptions
import com.farfarfun.funread.api.saveReadingSimulation
import com.farfarfun.funread.constant.AppLog
import android.annotation.SuppressLint
import android.content.pm.ActivityInfo
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import androidx.activity.viewModels
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.CharsetSetting
import com.farfarfun.funread.base.chooseCharset
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.api.matchesPageKey
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.config.BgTextConfigDialog
import com.farfarfun.funread.ui.book.read.config.ClickActionConfigDialog
import com.farfarfun.funread.ui.book.read.config.PaddingConfigDialog
import com.farfarfun.funread.ui.book.read.config.PageKeyDialog
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.isTv
import com.farfarfun.funread.utils.setLightStatusBar
import com.farfarfun.funread.utils.setNavigationBarColorAuto
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import com.farfarfun.funread.utils.showDialogFragment
import java.time.LocalDate

/**
 * 阅读界面
 */
abstract class BaseReadBookActivity :
    VMBaseActivity<ReadBookViewModel>(layoutId = R.layout.activity_book_read, imageBg = false) {

    override val viewModel by viewModels<ReadBookViewModel>()
    protected val readView by screenView<ReadView>(R.id.read_view)
    protected val readMenu by screenView<ReadMenu>(R.id.read_menu)
    protected val searchMenu by screenView<SearchMenu>(R.id.search_menu)
    protected val readerNavigation by screenView<View>(R.id.navigation_bar)

    protected val menuLayoutIsVisible
        get() = bottomDialog > 0 || readMenu.barVisible || searchMenu.bottomMenuVisible

    var bottomDialog = 0
        set(value) {
            if (field != value) {
                field = value
                onBottomDialogChange()
            }
        }
    private val selectBookFolderResult = registerForActivityResult(HandleFileContract()) {
        viewModel.resumeAuthorizedBook(it.uri)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        ReadBook.msg = null
        setOrientation()
        upLayoutInDisplayCutoutMode()
        super.onCreate(savedInstanceState)
        readerNavigation.setOnApplyWindowInsetsListenerCompat { view, windowInsets ->
            val insets = windowInsets.getInsets(WindowInsetsCompat.Type.systemBars())
            view.updateLayoutParams {
                height = insets.bottom
            }
            windowInsets
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        readerNavigation.setBackgroundColor(bottomBackground)
        viewModel.permissionDenialLiveData.observe(this) {
            if (it == null || !viewModel.beginAuthorization(it)) return@observe
            selectBookFolderResult.launch {
                mode = HandleFileContract.DIR_SYS
                title = "选择书籍所在文件夹"
            }
        }
        if (!LocalConfig.readHelpVersionIsLast) {
            if (isTv) {
                showCustomPageKeyConfig()
            } else {
                showClickRegionalConfig()
            }
        }
    }

    private fun onBottomDialogChange() {
        when (bottomDialog) {
            0 -> onMenuHide()
            1 -> onMenuShow()
        }
    }

    open fun onMenuShow() {

    }

    open fun onMenuHide() {

    }

    fun showPaddingConfig() {
        showDialogFragment<PaddingConfigDialog>()
    }

    fun showBgTextConfig() {
        showDialogFragment<BgTextConfigDialog>()
    }

    fun showClickRegionalConfig() {
        showDialogFragment<ClickActionConfigDialog>()
    }

    private fun showCustomPageKeyConfig() {
        PageKeyDialog(this).show()
    }

    /**
     * 屏幕方向
     */
    @SuppressLint("SourceLockedOrientationActivity")
    fun setOrientation() {
        when (AppConfig.screenOrientation) {
            "0" -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            "1" -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            "2" -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            "3" -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR
            "4" -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_REVERSE_PORTRAIT
        }
    }

    /**
     * 更新状态栏,导航栏
     */
    fun upSystemUiVisibility(
        isInMultiWindow: Boolean,
        toolBarHide: Boolean = true,
        useBgMeanColor: Boolean = false
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.run {
                systemBarsBehavior =
                    android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                if (toolBarHide && ReadBookConfig.hideNavigationBar) {
                    hide(WindowInsets.Type.navigationBars())
                } else {
                    show(WindowInsets.Type.navigationBars())
                }
                if (toolBarHide && ReadBookConfig.hideStatusBar) {
                    hide(WindowInsets.Type.statusBars())
                } else {
                    show(WindowInsets.Type.statusBars())
                }
            }
        } else {
            upSystemUiVisibilityO(isInMultiWindow, toolBarHide)
        }
        if (toolBarHide) {
            setLightStatusBar(ReadBookConfig.durConfig.curStatusIconDark())
        } else {
            val statusBarColor =
                if (AppConfig.readBarStyleFollowPage
                    && ReadBookConfig.durConfig.curBgType() == 0
                    || useBgMeanColor
                ) {
                    ReadBookConfig.bgMeanColor
                } else {
                    ThemeConfig.palette.statusBar(AppConfig.isTransparentStatusBar)
                }
            setLightStatusBar(ColorUtils.isColorLight(statusBarColor))
        }
    }

    @Suppress("DEPRECATION")
    private fun upSystemUiVisibilityO(
        isInMultiWindow: Boolean,
        toolBarHide: Boolean = true
    ) {
        var flag = (View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                or View.SYSTEM_UI_FLAG_IMMERSIVE
                or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY)
        if (!isInMultiWindow) {
            flag = flag or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        }
        if (ReadBookConfig.hideNavigationBar) {
            flag = flag or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
            if (toolBarHide) {
                flag = flag or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
            }
        }
        if (ReadBookConfig.hideStatusBar && toolBarHide) {
            flag = flag or View.SYSTEM_UI_FLAG_FULLSCREEN
        }
        window.decorView.systemUiVisibility = flag
    }

    override fun upNavigationBarColor() {
        upNavigationBar()
        when {
            readMenu.barVisible -> super.upNavigationBarColor()
            searchMenu.bottomMenuVisible -> super.upNavigationBarColor()
            bottomDialog > 0 -> super.upNavigationBarColor()
            !AppConfig.immNavigationBar -> super.upNavigationBarColor()
            else -> setNavigationBarColorAuto(ReadBookConfig.bgMeanColor)
        }
    }

    @SuppressLint("RtlHardcoded")
    private fun upNavigationBar() {
        val navBgColor = if (readMenu.barVisible) {
            readMenu.menuBgColor
        } else {
            bottomBackground
        }
        readerNavigation.setBackgroundColor(navBgColor)
        readerNavigation.gone(!menuLayoutIsVisible)
    }

    /**
     * 保持亮屏
     */
    fun keepScreenOn(on: Boolean) {
        val isScreenOn =
            (window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
        if (on == isScreenOn) return
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    /**
     * 适配刘海
     */
    private fun upLayoutInDisplayCutoutMode() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (ReadBookConfig.readBodyToLh) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER
                }
            }
        }
    }

    fun showDownloadDialog() = editChapters(simulation = false)

    fun showSimulatedReading() = editChapters(simulation = true)

    internal fun saveSimulation(book: Book, start: Int, daily: Int, date: LocalDate, enabled: Boolean) {
        viewModel.executeLazy {
            saveReadingSimulation(book, start, daily, date, enabled)
        }.onSuccess {
            if (ReadBook.book === book) {
                ReadBook.clearTextChapter()
                viewModel.initData(intent)
            }
        }.onError { AppLog.put("保存模拟阅读设置失败", it, true) }.start()
    }

    fun showCharsetConfig() {
        chooseCharset(CharsetSetting.Reader)
    }

    fun showPageAnimConfig(success: () -> Unit) {
        val book = ReadBook.book ?: return
        val items = arrayListOf<String>()
        items.add(getString(R.string.btn_default_s))
        items.add(getString(R.string.page_anim_cover))
        items.add(getString(R.string.page_anim_slide))
        items.add(getString(R.string.page_anim_simulation))
        items.add(getString(R.string.page_anim_scroll))
        items.add(getString(R.string.page_anim_none))
        chooseOption(R.string.page_anim, items) { i ->
            if (book !== ReadBook.book || i !in items.indices) return@chooseOption
            book.setPageAnim(i - 1)
            book.saveReaderOptions()
            success()
        }
    }

    fun isPrevKey(keyCode: Int) = matchesPageKey(getPrefString(PreferKey.prevKeys), keyCode)

    fun isNextKey(keyCode: Int) = matchesPageKey(getPrefString(PreferKey.nextKeys), keyCode)
}
