package com.farfarfun.funread.receiver

import android.annotation.SuppressLint
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.appcompat.app.AppCompatActivity
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.main.MainActivity
import com.farfarfun.funread.utils.startActivity
import splitties.init.appCtx

class SharedReceiverActivity : AppCompatActivity() {

    private val receivingType = "text/plain"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initIntent()
        finish()
    }

    @SuppressLint("ObsoleteSdkInt")
    private fun initIntent() {
        when {
            intent.action == Intent.ACTION_SEND && intent.type == receivingType -> {
                intent.getStringExtra(Intent.EXTRA_TEXT)?.let {
                    dispose(it)
                }
            }
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                    && intent.action == Intent.ACTION_PROCESS_TEXT
                    && intent.type == receivingType -> {
                intent.getStringExtra(Intent.EXTRA_PROCESS_TEXT)?.let {
                    dispose(it)
                }
            }
            intent.getStringExtra("action") == "readAloud" -> {
                MediaButtonReceiver.readAloud(appCtx, false)
            }
        }
    }

    private fun dispose(text: String) {
        if (text.isBlank()) {
            return
        }
        val hasLink = if (NativeCore.available) {
            NativeCore.shareHasLink(text.toCharArray(), AppPattern.unicodeSpaces)
        } else {
            val pattern = Regex("http.+")
            text.splitToSequence(Regex("\\s")).any(pattern::matches)
        }
        if (hasLink) {
            startActivity<MainActivity>()
        } else {
            SearchActivity.start(this, text)
        }
    }
}
