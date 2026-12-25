package com.farfarfun.funread.ui.book.read

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.isLocalTxt
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import android.content.Context
import android.graphics.Color
import android.util.AttributeSet
import android.graphics.Rect
import android.view.MotionEvent
import android.view.Menu
import androidx.activity.OnBackPressedCallback
import androidx.core.content.ContextCompat
import android.widget.FrameLayout
import androidx.core.view.isVisible
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.help.source.getSourceType
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.buttonDisabledColor
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.browser.WebViewActivity
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.startActivity

class ReadMenu(context: Context, attrs: AttributeSet) : FrameLayout(context, attrs) {
    private val callBack get() = activity as ReadBookActivity
    private val controls = ReadControls(this)
    internal fun prepareToolbar(@Suppress("UNUSED_PARAMETER") menu: Menu) = Unit
    private val toolbar by lazy { context.commands(R.menu.book_read) }
    private val source by lazy { context.commands(R.menu.book_read_source) }
    private val longPress by lazy {
        mapOf(
            R.id.menu_change_source to context.commands(R.menu.book_read_change_source),
            R.id.menu_refresh to context.commands(R.menu.book_read_refresh)
        )
    }
    private var davBook: Book? = null
    private var davCheck: kotlinx.coroutines.Job? = null

    internal fun refreshToolbar(@Suppress("UNUSED_PARAMETER") menu: Menu? = null) {
        davCheck?.cancel()
        davBook = null
        val book = ReadBook.book ?: return
        if (!ReadBook.inBookshelf) return
        davCheck = callBack.lifecycleScope.launch {
            if (withContext(IO) { AppWebDav.isOk } && ReadBook.book === book) {
                davBook = book
                controls.update()
            }
        }
    }

    internal fun refreshChecks() = controls.update()

    private fun commands(sourceOnly: Boolean): List<ReaderCommand> {
        val book = ReadBook.book ?: return emptyList()
        val chapter = ReadBook.curTextChapter
        val flags = NativeCore.readerToolbar(ReadBook.isLocalBook, book.isLocalTxt, book.isEpub,
            ReadBook.inBookshelf, davBook === book, AppConfig.showReadTitleBarAddition)
        if (sourceOnly) {
            if (flags and 16 == 0) return emptyList()
            val available = NativeCore.readerSourceActions(!ReadBook.bookSource?.loginUrl.isNullOrEmpty(),
                chapter?.isVip == true, chapter?.isPay == true)
            return source.filter {
                when (it.id) {
                    R.id.menu_login -> available and 1 != 0
                    R.id.menu_chapter_pay -> available and 2 != 0
                    else -> true
                }
            }
        }
        return toolbar.mapNotNull { command ->
            val visible = when (command.group) {
                R.id.menu_group_on_line -> flags and 1 != 0
                R.id.menu_group_local -> flags and 1 == 0
                R.id.menu_group_text -> flags and 2 != 0
                R.id.menu_group_epub -> flags and 4 != 0
                else -> when (command.id) {
                    R.id.menu_reverse_content -> flags and 1 != 0
                    R.id.menu_get_progress, R.id.menu_cover_progress -> flags and 8 != 0
                    else -> command.visible
                }
            }
            if (!visible) return@mapNotNull null
            val checked = when (command.id) {
                R.id.menu_enable_replace -> book.getUseReplaceRule()
                R.id.menu_same_title_removed -> chapter?.sameTitleRemoved == true
                R.id.menu_re_segment -> book.getReSegment()
                R.id.menu_del_ruby_tag -> book.getDelTag(Book.rubyTag)
                R.id.menu_del_h_tag -> book.getDelTag(Book.hTag)
                else -> null
            }
            command.copy(checked = checked, children = longPress[command.id].orEmpty().filter { it.visible })
        }
    }

    var canShowMenu = false
    val barVisible get() = isVisible && popup == null
    private var popup: Map<String, Any>? = null
    private val popupBounds = Rect()
    private var onChoice: ((Int) -> Unit)? = null
    private var onHold: (() -> Unit)? = null
    private val imageBack = object : OnBackPressedCallback(true) {
        override fun handleOnBackPressed() = dismissPopup(image = true)
    }

    internal fun showPopup(
        items: List<String>, x: Int, y: Int, above: Boolean, expanded: Boolean,
        hold: (() -> Unit)? = null, select: (Int) -> Unit
    ) {
        if (barVisible || items.isEmpty()) return
        imageBack.remove()
        if (hold == null) callBack.onBackPressedDispatcher.addCallback(callBack, imageBack)
        popupBounds.setEmpty()
        revision++
        popup = mapOf(
            "revision" to revision, "items" to items, "x" to x, "y" to y, "above" to above,
            "expanded" to expanded, "image" to (hold == null),
            "card" to ContextCompat.getColor(context, R.color.background_card),
            "color" to ContextCompat.getColor(context, R.color.primaryText)
        )
        onChoice = select
        onHold = hold
        isVisible = true
        controls.show()
    }

    internal fun updateExpansion(expanded: Boolean) {
        val current = popup ?: return
        if (onHold == null) return
        popup = current + ("expanded" to expanded)
        controls.update()
    }

    internal fun dismissPopup(image: Boolean) {
        if (popup == null || image != (onHold == null)) return
        imageBack.remove()
        popup = null
        onChoice = null
        onHold = null
        isVisible = false
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (popup != null && event.actionMasked == MotionEvent.ACTION_DOWN &&
            !popupBounds.contains(event.x.toInt(), event.y.toInt())) {
            if (onHold != null) return false
            dismissPopup(image = true)
            return true
        }
        return super.dispatchTouchEvent(event)
    }

    internal fun popupCommand(args: List<*>) {
        val current = popup ?: return
        if (args.firstOrNull() != revision) return
        when (args.getOrNull(1)) {
            "bounds" -> if (args.size == 6 && args.drop(2).all { it is Int }) {
                popupBounds.set(args[2] as Int, args[3] as Int, args[4] as Int, args[5] as Int)
            }
            "hold" -> onHold?.invoke()
            "choose" -> {
                val index = args.getOrNull(2) as? Int ?: return
                if (index in (current["items"] as List<*>).indices) onChoice?.invoke(index)
            }
        }
    }

    private var revision = 0
    private var animate = false
    private var closing = false
    private var onMenuOutEnd: (() -> Unit)? = null
    private var confirmSkipToChapter = false
    internal var previousEnabled = false
        private set
    internal var nextEnabled = false
        private set
    internal var seekMax = 100
        private set
    internal var seekPosition = 0
        private set
    internal var autoPageActive = false
        private set
    private val immersive get() = AppConfig.readBarStyleFollowPage && ReadBookConfig.durConfig.curBgType() == 0
    val menuBgColor get() = if (immersive) {
        runCatching { Color.parseColor(ReadBookConfig.durConfig.curBgStr()) }.getOrDefault(context.bottomBackground)
    } else context.bottomBackground
    internal val menuTextColor get() = if (immersive) ReadBookConfig.durConfig.curTextColor()
        else context.getPrimaryTextColor(ColorUtils.isColorLight(menuBgColor))
    private val brightnessVisible get() = context.getPrefBoolean(PreferKey.showBrightnessView, true)
    private val automatic get() = context.getPrefBoolean("brightnessAuto", true)

    init {
        applyBrightness(AppConfig.readBrightness)
    }

    private fun applyBrightness(value: Int) {
        val window = activity?.window ?: return
        val brightness = NativeCore.readerBrightness(brightnessVisible, automatic, value)
        window.attributes = window.attributes.apply { screenBrightness = brightness }
    }

    fun upBrightnessState() {
        applyBrightness(AppConfig.readBrightness)
        controls.update()
    }

    fun reset() = upBrightnessState()
    fun refreshMenuColorFilter() = controls.update()

    internal fun state(): Map<String, Any> {
        val chapter = ReadBook.curTextChapter
        val local = ReadBook.isLocalBook
        val bookSource = ReadBook.bookSource
        return mapOf(
            "popup" to (popup ?: emptyMap<String, Any>()),
            "revision" to revision, "animate" to animate, "closing" to closing,
            "title" to ReadBook.book?.name.orEmpty(), "actions" to commands(false).map { it.data() },
            "content" to context.getString(R.string.content), "more" to context.getString(R.string.more_menu),
            "primary" to if (immersive) menuBgColor else context.primaryColor,
            "titleText" to if (immersive) menuTextColor else context.getPrimaryTextColor(ColorUtils.isColorLight(context.primaryColor)),
            "addition" to AppConfig.showReadTitleBarAddition,
            "chapter" to chapter?.title.orEmpty(),
            "url" to if (local) "" else chapter?.chapter?.getAbsoluteURL().orEmpty(),
            "source" to if (local) "" else (bookSource?.bookSourceName ?: context.getString(R.string.book_source)),
            "sourceActions" to commands(true).map { it.data() },
            "brightnessVisible" to brightnessVisible, "automatic" to automatic,
            "brightness" to AppConfig.readBrightness.coerceIn(0, 255),
            "right" to AppConfig.brightnessVwPos, "disabled" to context.buttonDisabledColor
        )
    }

    fun runMenuIn(anim: Boolean = !AppConfig.isEInkMode) {
        if (barVisible && !closing) return
        dismissPopup(image = true)
        dismissPopup(image = false)
        revision++
        animate = anim
        closing = false
        callBack.onMenuShow()
        refreshToolbar()
        upBookView()
        isVisible = true
        callBack.upSystemUiVisibility()
        controls.show()
    }

    fun runMenuOut(anim: Boolean = !AppConfig.isEInkMode, onMenuOutEnd: (() -> Unit)? = null) {
        if (closing || !barVisible) return
        revision++
        animate = anim
        closing = true
        callBack.onMenuHide()
        this.onMenuOutEnd = onMenuOutEnd
        if (anim) controls.update() else hide()
    }

    private fun hide() {
        visibility = INVISIBLE
        canShowMenu = false
        closing = false
        val done = onMenuOutEnd
        onMenuOutEnd = null
        done?.invoke()
        callBack.upSystemUiVisibility()
    }

    private fun openChapterUrl() {
        if (ReadBook.isLocalBook) return
        val chapter = ReadBook.curTextChapter ?: return
        val url = chapter.chapter.getAbsoluteURL()
        if (AppConfig.readUrlInBrowser) {
            context.openUrl(url.substringBefore(",{"))
        } else {
            val bookSource = ReadBook.bookSource
            context.startActivity<WebViewActivity> {
                putExtra("title", chapter.title)
                putExtra("url", url)
                putExtra("sourceOrigin", bookSource?.bookSourceUrl)
                putExtra("sourceName", bookSource?.bookSourceName)
                putExtra("sourceType", bookSource?.getSourceType())
            }
        }
    }

    private fun selectAction(id: Int) {
        if (commands(false).none { it.id == id || it.children.any { child -> child.id == id } } &&
            commands(true).none { it.id == id }) return
        when (id) {
            R.id.menu_login -> callBack.showLogin()
            R.id.menu_chapter_pay -> callBack.payAction()
            R.id.menu_edit_source -> callBack.openSourceEditActivity()
            R.id.menu_disable_source -> callBack.disableSource()
            else -> callBack.runReaderCommand(id)
        }
        controls.update()
    }

    internal fun onReadAction(action: String, value: Int?) {
        if (!barVisible) return
        if (closing) {
            if (action == "hidden" && value == revision) hide()
            return
        }
        when (action) {
            "shown" -> if (value == revision) {
                callBack.upSystemUiVisibility()
                if (!LocalConfig.readMenuHelpVersionIsLast) callBack.showHelp()
            }
            "action" -> selectAction(value ?: return)
            "back" -> callBack.supportFinishAfterTransition()
            "info" -> callBack.openBookInfoActivity()
            "chapter" -> openChapterUrl()
            "browser" -> if (!ReadBook.isLocalBook) confirmBrowser()
            "automatic" -> {
                context.putPrefBoolean("brightnessAuto", !automatic)
                upBrightnessState()
            }
            "brightness", "saveBrightness" -> if (!automatic && brightnessVisible && value != null && value in 0..255) {
                applyBrightness(value)
                if (action == "saveBrightness") {
                    AppConfig.readBrightness = value
                    controls.update()
                }
            }
            "side" -> {
                AppConfig.brightnessVwPos = !AppConfig.brightnessVwPos
                controls.update()
            }
            "seek" -> finishSeek(value ?: return)
            "dismiss" -> runMenuOut()
            "search" -> runMenuOut { callBack.openSearchActivity(null) }
            "auto" -> runMenuOut { callBack.autoPage() }
            "replace" -> callBack.openReplaceRule()
            "night" -> {
                AppConfig.isNightTheme = !AppConfig.isNightTheme
                ThemeConfig.applyDayNight(context)
            }
            "previous" -> if (previousEnabled) ReadBook.moveToPrevChapter(upContent = true, toLast = false)
            "next" -> if (nextEnabled) ReadBook.moveToNextChapter(true)
            "catalog" -> runMenuOut { callBack.openChapterList() }
            "aloud" -> runMenuOut { callBack.onClickReadAloud() }
            "aloudSettings" -> runMenuOut { callBack.showReadAloudDialog() }
            "style" -> runMenuOut { callBack.showReadStyle() }
            "settings" -> runMenuOut { callBack.showMoreSetting() }
        }
    }

    internal fun finishSeek(position: Int) {
        seekPosition = position.coerceIn(0, seekMax)
        when (AppConfig.progressBarBehavior) {
            "page" -> ReadBook.skipToPage(seekPosition)
            "chapter" -> {
                if (confirmSkipToChapter) {
                    callBack.skipToChapter(seekPosition)
                } else {
                    confirmChapter()
                }
            }
        }
    }

    internal fun acceptChapter() {
        confirmSkipToChapter = true
        callBack.skipToChapter(seekPosition)
    }

    fun upBookView() {
        previousEnabled = ReadBook.curTextChapter != null && ReadBook.durChapterIndex != 0
        nextEnabled = ReadBook.curTextChapter != null && ReadBook.durChapterIndex != ReadBook.simulatedChapterSize - 1
        upSeekBar()
    }

    fun upSeekBar() {
        when (AppConfig.progressBarBehavior) {
            "page" -> ReadBook.curTextChapter?.let {
                seekMax = (it.pageSize - 1).coerceAtLeast(0)
                seekPosition = ReadBook.durPageIndex.coerceIn(0, seekMax)
            }
            "chapter" -> {
                seekMax = (ReadBook.simulatedChapterSize - 1).coerceAtLeast(0)
                seekPosition = ReadBook.durChapterIndex.coerceIn(0, seekMax)
            }
        }
        controls.update()
    }

    fun setSeekPage(seek: Int) {
        seekPosition = seek.coerceIn(0, seekMax)
        controls.update()
    }

    fun setAutoPage(autoPage: Boolean) {
        autoPageActive = autoPage
        controls.update()
    }

    interface CallBack {
        fun autoPage()
        fun openReplaceRule()
        fun openChapterList()
        fun openSearchActivity(searchWord: String?)
        fun openSourceEditActivity()
        fun openBookInfoActivity()
        fun showReadStyle()
        fun showMoreSetting()
        fun showReadAloudDialog()
        fun upSystemUiVisibility()
        fun onClickReadAloud()
        fun showHelp()
        fun showLogin()
        fun payAction()
        fun disableSource()
        fun skipToChapter(index: Int)
        fun onMenuShow()
        fun onMenuHide()
    }

}
