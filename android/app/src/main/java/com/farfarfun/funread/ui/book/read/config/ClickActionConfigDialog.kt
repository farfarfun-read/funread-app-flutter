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
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.utils.getCompatColor

/**
 * 点击区域设置
 */
class ClickActionConfigDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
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
        override val labels = mapOf("title" to R.string.click_regional_config,
            "close" to R.string.close, "select" to R.string.select_action)

        override fun settings() = mapOf(
            "card" to getCompatColor(R.color.translucent),
            "cells" to AppConfig.clickActions,
            "actions" to listOf(
                R.string.non_action, R.string.menu, R.string.next_page,
                R.string.prev_page, R.string.next_chapter, R.string.previous_chapter,
                R.string.read_aloud_prev_paragraph, R.string.read_aloud_next_paragraph, R.string.bookmark_add,
                R.string.edit_content, R.string.replace_state_change, R.string.chapter_list,
                R.string.search_content, R.string.sync_book_progress_t, R.string.read_aloud_pause_resume
            ).map { getString(it) }
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "close" -> host.dismissAllowingStateLoss()
                "save" -> AppConfig.setClickAction(
                    requireNotNull(call.argument<Int>("index")), requireNotNull(call.argument<Int>("action"))
                )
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