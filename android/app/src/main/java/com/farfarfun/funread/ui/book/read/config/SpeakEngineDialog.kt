package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.ui.association.ImportHttpTtsDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * tts引擎管理
 */
class SpeakEngineDialog : SpeakEngineList() {

    private val ttsUrlKey = "ttsUrlKey"
    private val callBack: CallBack? get() = parentFragment as? CallBack
    private val importDocResult = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            showDialogFragment(ImportHttpTtsDialog(uri.toString()))
        }
    }
    private val exportDirResult = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportPath(requireContext(), uri.toString()).show(this)
        }
    }

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        attachList()
        initData()
    }

    override fun commitChoice(bookOnly: Boolean) {
        viewModel.save(bookOnly) {
            if (!isAdded) return@save
            callBack?.upSpeakEngineSummary()
            dismissAllowingStateLoss()
        }
    }

    private fun initData() {
        viewLifecycleOwner.lifecycleScope.launch {
            SpeechEngines.rows().conflate().collect {
                viewModel.update(it)
                adapter.setItems(it)
            }
        }
    }

    override fun menuAction(id: Int) {
        when (id) {
            R.string.add -> showDialogFragment<HttpTtsEditDialog>()
            R.string.import_default_rule -> viewModel.importDefault()
            R.string.import_local -> importDocResult.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }

            R.string.import_on_line -> importAlert()
            R.string.export -> viewModel.export { bytes ->
                if (!isAdded) return@export
                exportDirResult.launch {
                    mode = HandleFileContract.EXPORT
                    fileData = HandleFileContract.FileData("httpTts.json", bytes, "application/json")
                }
            }

        }
    }

    private fun importAlert() {
        onlineImport(ttsUrlKey) { showDialogFragment(ImportHttpTtsDialog(it)) }.show(this)
    }

    override fun chooseHttp(httpTTS: HttpTTS) {
        val id = httpTTS.id.toString()
        upTts(id)
        if (httpTTS.loginUrl.isNullOrBlank()) return
        viewLifecycleOwner.lifecycleScope.launch {
            val needsLogin = withContext(IO) {
                SpeechEngines.http(id) == httpTTS && httpTTS.getLoginInfo().isNullOrBlank()
            }
            if (!needsLogin || ttsEngine != id || !isResumed) return@launch
            startActivity<SourceLoginActivity> {
                putExtra("type", "httpTts")
                putExtra("key", id)
            }
        }
    }

    interface CallBack {
        fun upSpeakEngineSummary()
    }

}
