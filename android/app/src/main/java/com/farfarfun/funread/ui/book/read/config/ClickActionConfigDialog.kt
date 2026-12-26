package com.farfarfun.funread.ui.book.read.config

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.base.ReaderPane
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.base.ReaderChoiceDialog
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.putPrefInt

/**
 * 点击区域设置
 */
class ClickActionConfigDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    private val keys = listOf(
        PreferKey.clickActionTL, PreferKey.clickActionTC, PreferKey.clickActionTR,
        PreferKey.clickActionML, PreferKey.clickActionMC, PreferKey.clickActionMR,
        PreferKey.clickActionBL, PreferKey.clickActionBC, PreferKey.clickActionBR
    )
    private val actions by lazy {
        linkedMapOf(
            Pair(-1, getString(R.string.non_action)),
            Pair(0, getString(R.string.menu)),
            Pair(1, getString(R.string.next_page)),
            Pair(2, getString(R.string.prev_page)),
            Pair(3, getString(R.string.next_chapter)),
            Pair(4, getString(R.string.previous_chapter)),
            Pair(5, getString(R.string.read_aloud_prev_paragraph)),
            Pair(6, getString(R.string.read_aloud_next_paragraph)),
            Pair(7, getString(R.string.bookmark_add)),
            Pair(8, getString(R.string.edit_content)),
            Pair(9, getString(R.string.replace_state_change)),
            Pair(10, getString(R.string.chapter_list)),
            Pair(11, getString(R.string.search_content)),
            Pair(12, getString(R.string.sync_book_progress_t)),
            Pair(13, getString(R.string.read_aloud_pause_resume))
        )
    }

    override fun onStart() {
        super.onStart()
        dialog?.window?.run {
            setBackgroundDrawableResource(R.color.transparent)
            setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        (activity as ReadBookActivity).bottomDialog--
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        (activity as ReadBookActivity).bottomDialog++
        view.setBackgroundColor(getCompatColor(R.color.translucent))
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Grid()).commitNow()
        }
    }

    class Grid : ReaderPane("tapGrid") {
        private val host get() = requireParentFragment() as ClickActionConfigDialog
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("title" to R.string.click_regional_config, "close" to R.string.close)

        override fun settings() = mapOf(
            "card" to getCompatColor(R.color.translucent),
            "cells" to host.keys.indices.map { host.actions[AppConfig.clickActionAt(it)].orEmpty() }
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "close" -> host.dismissAllowingStateLoss()
                "select" -> {
                    val zone = call.arguments as Int
                    val key = host.keys.getOrNull(zone) ?: error("Unknown tap zone")
                    val actions = host.actions
                    val index = ReaderChoiceDialog.choose(childFragmentManager,
                        getString(R.string.select_action), actions.values.toList()) ?: return null
                    if (!isAdded) return null
                    val action = actions.keys.elementAt(index)
                    putPrefInt(key, action)
                    channel.invokeMethod("changed", mapOf("index" to zone, "title" to actions[action]))
                }
                else -> error("Unknown grid action")
            }
            return null
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        AppConfig.detectClickArea()
    }

}