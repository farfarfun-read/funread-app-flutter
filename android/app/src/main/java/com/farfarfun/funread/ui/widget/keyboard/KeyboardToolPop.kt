package com.farfarfun.funread.ui.widget.keyboard

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.base.ReaderChoiceDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.utils.showDialogFragment
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch

object KeyboardToolPop {
    interface CallBack {

        fun helpActions(): List<SelectItem<String>> = arrayListOf()

        fun onHelpActionSelect(action: String)

        fun sendText(text: String)

    }

}


abstract class KeyboardPane(page: String) : ReaderPane(page) {
    private var keys: Job? = null

    protected fun watchKeys() {
        if (keys?.isActive == true || activity !is KeyboardToolPop.CallBack) return
        keys = viewLifecycleOwner.lifecycleScope.launch {
            appDb.observe("keyboardAssists") { appDb.readHandle() }
                .catch { emit(0L) }.collect { channel.invokeMethod("keys", it) }
        }
    }

    protected suspend fun keyboardHelp() {
        val host = activity as? KeyboardToolPop.CallBack ?: return
        val options = host.helpActions()
        val titles = listOf(getString(R.string.assists_key_config)) + options.map { it.title }
        val index = ReaderChoiceDialog.choose(childFragmentManager, getString(R.string.help), titles) ?: return
        if (!isAdded) return
        if (index == 0) showDialogFragment<KeyboardAssistsConfig>()
        else options.getOrNull(index - 1)?.let { host.onHelpActionSelect(it.value) }
    }
}
