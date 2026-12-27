package com.farfarfun.funread.ui.widget.keyboard

import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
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
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.assists_key_config, "add" to R.string.add,
            "edit" to R.string.edit
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "open" -> capturePickerBack((requireParentFragment() as KeyboardAssistsConfig).dialog)
                "close" -> releasePickerBack()
                "load", "save", "delete", "move" -> return withContext(IO) {
                    if (call.method != "load") {
                        val args = requireNotNull(call.arguments<Map<String, Any>>())
                        appDb.runInTransaction(Runnable {
                            check((args["revision"] as Number).toLong() == appDb.revision("keyboardAssists"))
                            appDb.changeRules("keyboard", (args - "revision") + ("action" to call.method))
                        })
                    }
                    mapOf("revision" to appDb.revision("keyboardAssists"), "store" to appDb.readHandle())
                }
                else -> error("Unknown keyboard action")
            }
            return null
        }
    }
}
