package com.farfarfun.funread.ui.book.read

import android.content.Context
import android.graphics.Color
import android.util.AttributeSet
import android.view.Menu
import android.widget.FrameLayout
import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.MangaStatus
import com.farfarfun.funread.ui.book.manga.ReadMangaActivity
import com.farfarfun.funread.utils.activity

class MangaMenu(context: Context, attrs: AttributeSet) : FrameLayout(context, attrs) {
    private val host get() = activity as ReadMangaActivity
    internal var showing = false
        private set
    internal fun prepareToolbar(@Suppress("UNUSED_PARAMETER") menu: Menu) = Unit
    private val actions by lazy { context.commands(R.menu.book_manga) }

    private val icons = mapOf(
        R.id.menu_change_source to R.drawable.ic_exchange,
        R.id.menu_refresh to R.drawable.ic_refresh_black_24dp,
        R.id.menu_catalog to R.drawable.ic_toc
    )
    private var seekMax = 100
    private var seekPosition = 0
    private var revision = 0
    private var animate = false
    private var closing = false
    var canShowMenu = false

    internal fun appearance() = mapOf(
        "icons" to icons.mapKeys { it.key.toString() }.mapValues { context.drawableBytes(it.value) },
        "ink" to AppConfig.isEInkMode,
        "background" to if (AppConfig.isEInkMode) Color.WHITE else context.bottomBackground,
        "content" to context.getString(R.string.content),
        "more" to context.getString(R.string.more_menu)
    )

    internal fun state(): Map<String, Any> = mapOf(
        "manga" to true, "previous" to (ReadManga.durChapterIndex > 0), "next" to ReadManga.hasNextChapter,
        "max" to seekMax, "position" to seekPosition,
        "title" to ReadManga.book?.name.orEmpty(),
        "revision" to revision, "animate" to animate, "closing" to closing,
        "actions" to actions.mapNotNull {
            if (!host.controls.visible(it.id)) null else it.copy(
                title = host.mangaTitle(it.id) ?: it.title, checked = host.controls.checked(it.id)
            ).data()
        }
    )

    fun runMenuIn(anim: Boolean = !AppConfig.isEInkMode) {
        if (showing && !closing) return
        revision++
        closing = false
        animate = anim
        showing = true
        host.setupSystemBar()
        host.upSystemUiVisibility(true)
    }

    fun runMenuOut(anim: Boolean = !AppConfig.isEInkMode) {
        if (!showing || closing) return
        revision++
        closing = true
        animate = anim
        if (anim) refresh() else hide()
    }

    private fun hide() {
        showing = false
        closing = false
        canShowMenu = false
        host.upSystemUiVisibility(false)
    }

    fun refresh() {
        if (showing) (host.supportFragmentManager.findFragmentById(id) as? MangaStatus)?.refreshMenu()
    }

    fun upSeekBar(value: Int, count: Int) {
        seekMax = (count - 1).coerceAtLeast(0)
        seekPosition = value.coerceIn(0, seekMax)
        refresh()
    }

    internal fun onReadAction(action: String, index: Int?) {
        if (!showing) return
        if (closing) {
            if (action == "hidden" && index == revision) hide()
            return
        }
        when (action) {
            "back" -> host.supportFinishAfterTransition()
            "info" -> host.openBookInfoActivity()
            "dismiss" -> runMenuOut()
            "previous" -> ReadManga.moveToPrevChapter(true)
            "next" -> ReadManga.moveToNextChapter(true)
            "seekTo" -> if (index != null && index in 0..seekMax) {
                seekPosition = index
                host.skipToPage(index)
            }
            "action" -> {
                if (index == null || actions.none { it.id == index } || !host.controls.visible(index)) return
                host.runMangaCommand(index)
            }
        }
    }

    interface CallBack {
        fun openBookInfoActivity()
        fun upSystemUiVisibility(menuIsVisible: Boolean)
        fun skipToPage(index: Int)
    }
}
