package com.farfarfun.funread.ui.book.read

import android.content.Context
import android.graphics.Color
import android.util.AttributeSet
import android.view.MenuItem
import android.widget.FrameLayout
import androidx.appcompat.widget.PopupMenu
import androidx.core.view.isVisible
import androidx.core.view.iterator
import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.ReadMangaActivity
import com.farfarfun.funread.utils.activity

class MangaMenu(context: Context, attrs: AttributeSet) : FrameLayout(context, attrs) {
    private val host get() = activity as ReadMangaActivity
    private val controls = ReadControls(this, this)
    // Inflate the localized action metadata only. Flutter renders both bars and the popup.
    private val actions by lazy {
        PopupMenu(context, this).menu.also { host.onCompatCreateOptionsMenu(it) }
    }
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
        "manga" to true, "previous" to true, "next" to true,
        "max" to seekMax, "position" to seekPosition,
        "title" to ReadManga.book?.name.orEmpty(),
        "revision" to revision, "animate" to animate, "closing" to closing,
        "actions" to buildList<Map<String, Any>> {
            for (item in actions) {
                if (!item.isVisible) continue
                add(buildMap {
                    put("id", item.itemId)
                    put("title", item.title.toString())
                    if (item.isCheckable) put("checked", item.isChecked)
                })
            }
        }
    )

    fun runMenuIn(anim: Boolean = !AppConfig.isEInkMode) {
        if (isVisible && !closing) return
        revision++
        closing = false
        animate = anim
        isVisible = true
        host.upSystemUiVisibility(true)
        controls.show()
    }

    fun runMenuOut(anim: Boolean = !AppConfig.isEInkMode) {
        if (!isVisible || closing) return
        revision++
        closing = true
        animate = anim
        if (anim) controls.update() else hide()
    }

    private fun hide() {
        visibility = INVISIBLE
        closing = false
        canShowMenu = false
        host.upSystemUiVisibility(false)
    }

    fun refresh() {
        if (isVisible) controls.update()
    }

    fun upSeekBar(value: Int, count: Int) {
        seekMax = (count - 1).coerceAtLeast(0)
        seekPosition = value.coerceIn(0, seekMax)
        refresh()
    }

    internal fun onReadAction(action: String, index: Int?) {
        if (!isVisible) return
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
                val item: MenuItem = actions.findItem(index ?: return) ?: return
                if (!item.isVisible || !item.isEnabled) return
                host.onCompatOptionsItemSelected(item)
                controls.update()
            }
        }
    }

    interface CallBack {
        fun openBookInfoActivity()
        fun upSystemUiVisibility(menuIsVisible: Boolean)
        fun skipToPage(index: Int)
    }
}
