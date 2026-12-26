package com.farfarfun.funread.ui.widget.keyboard

import com.farfarfun.funread.R
import com.farfarfun.funread.api.KeyboardApi
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class KeyboardAssistsConfig : ReaderListDialog() {
    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    class Panel : ReaderPane("keyboardAssists") {
        private val api = KeyboardApi()
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.assists_key_config, "add" to R.string.add,
            "edit" to R.string.edit
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "open" -> capturePickerBack((requireParentFragment() as KeyboardAssistsConfig).dialog)
                "close" -> releasePickerBack()
                "load" -> return withContext(IO) { api.rows(null) }
                "save", "delete", "move" -> {
                    val args = requireNotNull(call.arguments<Map<String, Any>>())
                    return withContext(IO) { api.rows(args + ("action" to call.method)) }
                }
                else -> error("Unknown keyboard action")
            }
            return null
        }
    }
}
