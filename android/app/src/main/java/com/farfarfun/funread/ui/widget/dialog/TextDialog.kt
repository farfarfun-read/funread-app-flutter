package com.farfarfun.funread.ui.widget.dialog

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.utils.setLayout
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal fun plainTextPreview(content: String): String =
    if (content.length >= 32 * 1024) content.substring(0, 32 * 1024) + "\n\n数据太大，无法全部显示…"
    else content

class TextDialog() : ReaderListDialog(fullWidth = true) {

    enum class Mode {
        MD, HTML, TEXT
    }

    constructor(
        title: String,
        content: String?,
        mode: Mode = Mode.TEXT,
        time: Long = 0,
        autoClose: Boolean = false
    ) : this() {
        arguments = Bundle().apply {
            putString("title", title)
            putString("content", IntentData.put(content))
            putString("mode", mode.name)
            putLong("time", time)
            putBoolean("autoClose", autoClose)
        }
        isCancelable = false
    }

    internal var seconds = 0
        private set

    override fun panel() = PlainTextPanel().apply {
        val args = this@TextDialog.arguments
        val content = IntentData.get<String>(args?.getString("content")).orEmpty()
        val mode = args?.getString("mode") ?: Mode.TEXT.name
        requireArguments().putString("text", if (mode == Mode.TEXT.name) plainTextPreview(content) else content)
    }

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        var remaining = arguments?.getLong("time") ?: 0L
        val autoClose = remaining > 0 && arguments?.getBoolean("autoClose") == true
        seconds = (remaining / 1000).toInt()
        super.onFragmentCreated(view, savedInstanceState)
        val panel = childFragmentManager.findFragmentById(R.id.dialog_flutter_content) as PlainTextPanel
        viewLifecycleOwner.lifecycleScope.launch {
            while (remaining > 0L) {
                delay(1000)
                remaining -= 1000
                seconds = (remaining / 1000).toInt()
                panel.showSeconds(seconds)
            }
            view.post {
                dialog?.setCancelable(true)
                if (autoClose) dialog?.cancel()
            }
        }
    }
}
