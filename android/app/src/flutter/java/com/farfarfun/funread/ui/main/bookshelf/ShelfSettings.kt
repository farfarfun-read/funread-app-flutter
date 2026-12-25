package com.farfarfun.funread.ui.main.bookshelf

import androidx.core.content.edit
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall

internal fun BaseBookshelfFragment.showShelfSettings() = showDialogFragment<ShelfSettingsDialog>()

class ShelfSettingsDialog : ReaderFormDialog() {
    override fun panel() = Panel()

    class Panel : ReaderFormDialog.Editor("shelfSettings") {
        private var closed = false
        override val labels = mapOf(
            "title" to R.string.bookshelf_layout, "group" to R.string.group_style,
            "view" to R.string.view, "sort" to R.string.sort,
            "ok" to android.R.string.ok, "cancel" to android.R.string.cancel
        )

        private fun current() = with(AppConfig) {
            intArrayOf(bookGroupStyle, bookshelfLayout, bookshelfSort,
                showUnread.compareTo(false), showLastUpdateTime.compareTo(false),
                showWaitUpCount.compareTo(false), showBookshelfFastScroller.compareTo(false))
        }

        private fun store(before: IntArray, after: IntArray) {
            val keys = listOf(PreferKey.bookGroupStyle, PreferKey.bookshelfLayout, PreferKey.bookshelfSort,
                PreferKey.showUnread, PreferKey.showLastUpdateTime, PreferKey.showWaitUpCount,
                PreferKey.showBookshelfFastScroller)
            requireContext().defaultSharedPreferences.edit {
                keys.forEachIndexed { i, key ->
                    if (before[i] != after[i]) {
                        if (i < 3) putInt(key, after[i]) else putBoolean(key, after[i] == 1)
                    }
                }
            }
        }

        override fun settings(): Map<String, Any> {
            val before = current()
            val values = checkNotNull(NativeCore.shelfSettings(before, before))
            if (values[7] != 0) store(before, values)
            fun names(vararg ids: Int) = ids.map { getString(it) }
            return mapOf(
                "card" to requireContext().getColor(R.color.background_card),
                "values" to values.copyOf(7),
                "groups" to resources.getStringArray(R.array.group_style).toList(),
                "switches" to names(R.string.show_unread, R.string.show_last_update_time,
                    R.string.show_wait_up_count, R.string.show_bookshelf_fast_scroller),
                "layouts" to names(R.string.layout_list, R.string.layout_grid3, R.string.layout_grid4,
                    R.string.layout_grid5, R.string.layout_grid6),
                "sorts" to names(R.string.bookshelf_px_0, R.string.bookshelf_px_1, R.string.bookshelf_px_2,
                    R.string.bookshelf_px_3, R.string.bookshelf_px_4, R.string.bookshelf_px_5)
            )
        }

        override suspend fun handle(call: MethodCall) {
            if (closed) return
            val dialog = requireParentFragment() as ShelfSettingsDialog
            val shelf = dialog.requireParentFragment() as BaseBookshelfFragment
            val effects = when (call.method) {
                "save" -> {
                    val before = current()
                    val values = checkNotNull(NativeCore.shelfSettings(before, call.arguments as IntArray))
                    store(before, values)
                    values[7]
                }
                "cancel" -> 0
                else -> error("Unknown shelf action")
            }
            closed = true
            dialog.dismissAllowingStateLoss()
            if (effects and 4 != 0) shelf.upSort()
            if (effects and 8 != 0) postEvent(EventBus.BOOKSHELF_REFRESH, "")
            if (effects and 16 != 0) shelf.activityViewModel.postUpBooksLiveData(true)
            if (effects and 1 != 0) postEvent(EventBus.RECREATE, "")
            if (effects and 2 != 0) postEvent(EventBus.NOTIFY_MAIN, false)
        }
    }
}
