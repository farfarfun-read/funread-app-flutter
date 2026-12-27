package com.farfarfun.funread.ui.book.read

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.isLocalTxt
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import android.graphics.Color
import androidx.activity.OnBackPressedCallback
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
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.startActivity

class ReadMenu(internal val context: ReadBookActivity) {
    internal var visible = false
        private set

    private fun show() {
        visible = true
        context.readerSurface?.updateControls()
    }

    fun upSeekBar() {
        if (visible) context.readerSurface?.updateMenu()
    }

    private var davBook: Book? = null
    private var davCheck: kotlinx.coroutines.Job? = null

    internal fun refreshToolbar() {
        davCheck?.cancel()
        davBook = null
        val book = ReadBook.book ?: return
        if (!ReadBook.inBookshelf) return
        davCheck = context.lifecycleScope.launch {
            if (withContext(IO) { AppWebDav.isOk } && ReadBook.book === book) {
                davBook = book
                upSeekBar()
            }
        }
    }

    private fun commands(): List<String> {
        val book = ReadBook.book ?: return emptyList()
        val chapter = ReadBook.curTextChapter
        return checkNotNull(NativeCore.readerCommands(
            ReadBook.isLocalBook, book.isLocalTxt, book.isEpub, ReadBook.inBookshelf,
            davBook === book, AppConfig.showReadTitleBarAddition, !ReadBook.bookSource?.loginUrl.isNullOrEmpty(),
            chapter?.isVip == true, chapter?.isPay == true
        )).asList()
    }

    var canShowMenu = false
    val barVisible get() = visible && popup == null
    private var popup: Map<String, Any>? = null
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
        if (hold == null) context.onBackPressedDispatcher.addCallback(context, imageBack)
        revision++
        popup = mapOf(
            "revision" to revision, "items" to items, "x" to x, "y" to y, "above" to above,
            "expanded" to expanded, "image" to (hold == null),
            "card" to context.getColor(R.color.background_card),
            "color" to context.getColor(R.color.primaryText)
        )
        onChoice = select
        onHold = hold
        show()
    }

    internal fun updateExpansion(expanded: Boolean) {
        val current = popup ?: return
        if (onHold == null) return
        popup = current + ("expanded" to expanded)
        upSeekBar()
    }

    internal fun dismissPopup(image: Boolean) {
        if (popup == null || image != (onHold == null)) return
        imageBack.remove()
        popup = null
        onChoice = null
        onHold = null
        visible = false
        context.readerSurface?.updateControls()
    }

    internal fun popupCommand(args: List<*>) {
        val current = popup ?: return
        if (args.firstOrNull() != revision) return
        when (args.getOrNull(1)) {
            "dismiss" -> dismissPopup(image = true)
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
    private var confirmedBook: String? = null
    private var autoPageActive = false
    private val immersive get() = AppConfig.readBarStyleFollowPage && ReadBookConfig.durConfig.curBgType() == 0
    val menuBgColor get() = if (immersive) {
        runCatching { Color.parseColor(ReadBookConfig.durConfig.curBgStr()) }.getOrDefault(context.bottomBackground)
    } else context.bottomBackground
    private val menuTextColor get() = if (immersive) ReadBookConfig.durConfig.curTextColor()
        else context.getPrimaryTextColor(ColorUtils.isColorLight(menuBgColor))
    private val brightnessVisible get() = context.getPrefBoolean(PreferKey.showBrightnessView, true)
    private val automatic get() = context.getPrefBoolean("brightnessAuto", true)

    init {
        applyBrightness(AppConfig.readBrightness)
    }

    private fun applyBrightness(value: Int) {
        val window = context.window
        val brightness = NativeCore.readerBrightness(brightnessVisible, automatic, value)
        window.attributes = window.attributes.apply { screenBrightness = brightness }
    }

    fun upBrightnessState() {
        applyBrightness(AppConfig.readBrightness)
        upSeekBar()
    }

    internal fun state(): Map<String, Any> {
        val more = context.getString(R.string.more_menu)
        popup?.let { return mapOf("popup" to it, "more" to more) }
        val book = ReadBook.book
        val seek = seekState()
        val background = menuBgColor
        val chapter = ReadBook.curTextChapter
        val local = ReadBook.isLocalBook
        val bookSource = ReadBook.bookSource
        return mapOf(
            "popup" to emptyMap<String, Any>(),
            "revision" to revision, "animate" to animate, "closing" to closing,
            "title" to book?.name.orEmpty(), "actions" to commands(),
            "checks" to mapOf(
                "enable_replace" to (book?.getUseReplaceRule() == true),
                "same_title_removed" to (chapter?.sameTitleRemoved == true),
                "re_segment" to (book?.getReSegment() == true),
                "del_ruby_tag" to (book?.getDelTag(Book.rubyTag) == true),
                "del_h_tag" to (book?.getDelTag(Book.hTag) == true)
            ),
            "content" to context.getString(R.string.content), "more" to more,
            "floating" to background, "pressed" to ColorUtils.darkenColor(background),
            "night" to AppConfig.isNightTheme, "auto" to autoPageActive, "ink" to AppConfig.isEInkMode,
            "background" to if (AppConfig.isEInkMode) Color.WHITE else background,
            "text" to menuTextColor, "previous" to (seek[0] != 0), "next" to (seek[1] != 0),
            "max" to seek[2], "position" to seek[3], "seekContext" to seekContext(),
            "primary" to if (immersive) background else context.primaryColor,
            "titleText" to if (immersive) menuTextColor else context.getPrimaryTextColor(ColorUtils.isColorLight(context.primaryColor)),
            "addition" to AppConfig.showReadTitleBarAddition,
            "chapter" to chapter?.title.orEmpty(),
            "url" to if (local) "" else chapter?.chapter?.getAbsoluteURL().orEmpty(),
            "source" to if (local) "" else (bookSource?.bookSourceName ?: context.getString(R.string.book_source)),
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
        context.onMenuShow()
        refreshToolbar()
        show()
        context.upSystemUiVisibility()
    }

    fun runMenuOut(anim: Boolean = !AppConfig.isEInkMode, onMenuOutEnd: (() -> Unit)? = null) {
        if (closing || !barVisible) return
        revision++
        animate = anim
        closing = true
        context.onMenuHide()
        this.onMenuOutEnd = onMenuOutEnd
        if (anim) upSeekBar() else hide()
    }

    private fun hide() {
        visible = false
        context.readerSurface?.updateControls()
        canShowMenu = false
        closing = false
        val done = onMenuOutEnd
        onMenuOutEnd = null
        done?.invoke()
        context.upSystemUiVisibility()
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

    private fun selectAction(id: String) {
        if (id !in commands()) return upSeekBar()
        when (id) {
            "login" -> context.showLogin()
            "chapter_pay" -> context.payAction()
            "edit_source" -> context.openSourceEditActivity()
            "disable_source" -> context.disableSource()
            else -> context.runReaderCommand(id)
        }
        upSeekBar()
    }

    internal fun onReadAction(action: String, argument: Any?) {
        val value = argument as? Int
        if (!barVisible) return
        if (closing) {
            if (action == "hidden" && value == revision) hide()
            return
        }
        when (action) {
            "shown" -> if (value == revision) {
                context.upSystemUiVisibility()
                if (!LocalConfig.readMenuHelpVersionIsLast) context.showHelp()
            }
            "action" -> selectAction(argument as? String ?: return)
            "back" -> context.finishAfterTransition()
            "info" -> context.openBookInfoActivity()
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
                    upSeekBar()
                }
            }
            "side" -> {
                AppConfig.brightnessVwPos = !AppConfig.brightnessVwPos
                upSeekBar()
            }
            "seek" -> finishSeek(argument as? List<*> ?: return)
            "dismiss" -> runMenuOut()
            "search" -> runMenuOut { context.openSearchActivity(null) }
            "auto" -> runMenuOut { context.autoPage() }
            "replace" -> context.openReplaceRule()
            "night" -> {
                AppConfig.isNightTheme = !AppConfig.isNightTheme
                ThemeConfig.applyDayNight(context)
            }
            "previous" -> if (seekState()[0] != 0) ReadBook.moveToPrevChapter(upContent = true, toLast = false)
            "next" -> if (seekState()[1] != 0) ReadBook.moveToNextChapter(true)
            "catalog" -> runMenuOut { context.openChapterList() }
            "aloud" -> runMenuOut { context.onClickReadAloud() }
            "aloudSettings" -> runMenuOut { context.showReadAloudDialog() }
            "style" -> runMenuOut { context.showReadStyle() }
            "settings" -> runMenuOut { context.showMoreSetting() }
        }
    }

    private fun seekContext() = listOf(revision, ReadBook.book?.bookUrl, ReadBook.durChapterIndex,
        ReadBook.curTextChapter?.chapter?.url, AppConfig.progressBarBehavior, ReadBook.simulatedChapterSize)

    private fun seekState(confirmed: Boolean = confirmedBook != null && confirmedBook == ReadBook.book?.bookUrl) = checkNotNull(
        NativeCore.readerSeek(AppConfig.progressBarBehavior.orEmpty(), ReadBook.durChapterIndex,
            ReadBook.simulatedChapterSize, ReadBook.durPageIndex,
            ReadBook.curTextChapter?.pageSize ?: -1, confirmed)
    )

    private fun finishSeek(args: List<*>) {
        val position = args.getOrNull(1) as? Int ?: return upSeekBar()
        val state = seekState()
        if (args.firstOrNull() != seekContext() || position !in 0..state[2]) return upSeekBar()
        when (state[4]) {
            1 -> ReadBook.skipToPage(position)
            2 -> ReadBook.book?.let { confirmChapter(it.bookUrl, ReadBook.simulatedChapterSize, position) }
            3 -> context.skipToChapter(position)
            else -> upSeekBar()
        }
    }

    internal fun acceptChapter(bookUrl: String?, count: Int, position: Int) {
        val state = seekState(confirmed = true)
        if (bookUrl == null || bookUrl != ReadBook.book?.bookUrl || count != ReadBook.simulatedChapterSize ||
            state[4] != 3 || position !in 0..state[2]) return upSeekBar()
        confirmedBook = bookUrl
        context.skipToChapter(position)
    }

    fun setAutoPage(autoPage: Boolean) {
        autoPageActive = autoPage
        upSeekBar()
    }
}
