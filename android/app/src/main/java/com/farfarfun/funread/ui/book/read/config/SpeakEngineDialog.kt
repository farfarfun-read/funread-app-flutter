package com.farfarfun.funread.ui.book.read.config

import com.farfarfun.funread.api.saveReaderOptions
import android.os.Bundle
import android.view.MenuItem
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.widget.Toolbar
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.association.ImportHttpTtsDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.visible
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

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
        tvFooterLeft.setOnClickListener {
            ReadBook.book?.setTtsEngine(ttsEngine)
            ReadBook.book?.saveReaderOptions()
            callBack?.upSpeakEngineSummary()
            ReadAloud.upReadAloudClass()
            dismissAllowingStateLoss()
        }
        tvOk.setText(R.string.general)
        tvOk.visible()
        tvOk.setOnClickListener {
            ReadBook.book?.setTtsEngine(null)
            ReadBook.book?.saveReaderOptions()
            AppConfig.ttsEngine = ttsEngine
            callBack?.upSpeakEngineSummary()
            ReadAloud.upReadAloudClass()
            dismissAllowingStateLoss()
        }
        tvCancel.visible()
        tvCancel.setOnClickListener {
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
            appDb.httpTTSDao.flowAll().catch {
                AppLog.put("朗读引擎界面获取数据失败\n${it.localizedMessage}", it)
            }.flowOn(IO).conflate().collect {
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
            R.id.menu_export -> exportDirResult.launch {
                mode = HandleFileContract.EXPORT
                fileData = HandleFileContract.FileData(
                    "httpTts.json",
                    GSON.toJson(adapter.getItems()).toByteArray(),
                    "application/json"
                )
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
        if (!httpTTS.loginUrl.isNullOrBlank() && httpTTS.getLoginInfo().isNullOrBlank()) {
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
