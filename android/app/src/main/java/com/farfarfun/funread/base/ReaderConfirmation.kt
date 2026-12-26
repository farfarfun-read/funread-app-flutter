package com.farfarfun.funread.base

import android.app.Dialog
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.filletBackground
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall

internal fun FragmentActivity.readerConfirmation(
    titleId: Int, message: String, positive: Int = android.R.string.ok,
    negative: Int = com.farfarfun.funread.R.string.no, file: OriginalFileChoice? = null,
    answer: (Boolean?) -> Unit
): Dialog {
    val host = this
    val prompt = object : ReaderWindow(host, "readerPrompt"), DefaultLifecycleObserver {
        override val labels = buildMap {
            put("title", titleId)
            put("ok", positive)
            if (negative != 0) put("cancel", negative)
        }
        private val cloud = titleId == R.string.get_book_progress
        private var answered = false

        override fun settings() = buildMap<String, Any> {
            putAll(context.confirmationSettings(labels, message))
            put("cloud", cloud)
            if (file != null) {
                put("fileLabel", context.getString(R.string.delete_book_file))
                put("deleteFile", file.checked)
            }
        }

        private fun resize(dp: Int) {
            val decor = window?.decorView ?: return
            val height = dp.dpToPx() + decor.paddingTop + decor.paddingBottom
            val screen = host.windowManager.windowSize
            val width = if (cloud) minOf(screen.widthPixels, 560.dpToPx()) else (screen.widthPixels * .95f).toInt()
            setLayout(width, height.coerceAtMost(screen.heightPixels))
        }

        override fun onStart() {
            super<ReaderWindow>.onStart()
            if (AppConfig.isEInkMode) {
                window?.setDimAmount(0f)
                window?.setWindowAnimations(0)
                window?.setBackgroundDrawableResource(R.drawable.bg_eink_border_dialog)
            } else {
                window?.setBackgroundDrawable(context.filletBackground)
                window?.decorView?.clipToOutline = true
            }
            resize(164)
            host.lifecycle.addObserver(this)
        }

        override fun onDestroy(owner: LifecycleOwner) = dismiss()

        override fun onStop() {
            host.lifecycle.removeObserver(this)
            super<ReaderWindow>.onStop()
        }

        override fun handle(call: MethodCall) {
            when (call.method) {
                "height" -> resize(call.arguments as Int)
                "ok", "cancel" -> {
                    if (answered || !isShowing || host.isFinishing || host.isDestroyed) return
                    if (call.method == "ok" && file != null) {
                        file.checked = call.arguments as? Boolean ?: return
                    }
                    answered = true
                    // Reply to the channel before onStop detaches the engine.
                    panel.post {
                        if (isShowing && !host.isDestroyed && !host.isFinishing) {
                            dismiss()
                            answer(call.method == "ok")
                        }
                    }
                }
            }
        }
    }
    prompt.setOnCancelListener { answer(null) }
    if (!isFinishing && !isDestroyed) prompt.show()
    return prompt
}
