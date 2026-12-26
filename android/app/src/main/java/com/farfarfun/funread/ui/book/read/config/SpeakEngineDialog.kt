package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.MenuItem
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.widget.Toolbar
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.association.ImportHttpTtsDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.visible
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * tts引擎管理
 */
class SpeakEngineDialog() : SpeakEngineList(),
    Toolbar.OnMenuItemClickListener {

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
        initView()
        initMenu()
        initData()
    }

    private fun initView() = binding.run {
        toolBar.setBackgroundColor(primaryColor)
        toolBar.setTitle(R.string.speak_engine)
        attachList()
        tvFooterLeft.setText(R.string.book)
        tvFooterLeft.visible()
        tvFooterLeft.setOnClickListener { commitChoice(bookOnly = true) }
        tvOk.setText(R.string.general)
        tvOk.visible()
        tvOk.setOnClickListener { commitChoice(bookOnly = false) }
        tvCancel.visible()
        tvCancel.setOnClickListener {
            dismissAllowingStateLoss()
        }
    }

    private fun commitChoice(bookOnly: Boolean) {
        viewModel.save(bookOnly) {
            if (!isAdded) return@save
            callBack?.upSpeakEngineSummary()
            dismissAllowingStateLoss()
        }
    }

    private fun initMenu() = binding.run {
        toolBar.inflateMenu(R.menu.speak_engine)
        toolBar.menu.applyTint(requireContext())
        toolBar.setOnMenuItemClickListener(this@SpeakEngineDialog)
    }

    private fun initData() {
        viewLifecycleOwner.lifecycleScope.launch {
            SpeechEngines.rows().conflate().collect {
                viewModel.update(it)
                adapter.setItems(it)
            }
        }
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_add -> showDialogFragment<HttpTtsEditDialog>()
            R.id.menu_default -> viewModel.importDefault()
            R.id.menu_import_local -> importDocResult.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }

            R.id.menu_import_onLine -> importAlert()
            R.id.menu_export -> viewModel.export { bytes ->
                if (!isAdded) return@export
                exportDirResult.launch {
                    mode = HandleFileContract.EXPORT
                    fileData = HandleFileContract.FileData("httpTts.json", bytes, "application/json")
                }
            }

        }
        return true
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
