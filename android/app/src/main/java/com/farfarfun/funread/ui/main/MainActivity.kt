package com.farfarfun.funread.ui.main

import android.os.Bundle
import android.text.format.DateUtils
import androidx.activity.addCallback
import androidx.activity.viewModels
import androidx.core.view.postDelayed
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.R
import com.farfarfun.funread.api.mainPages
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppConst.appInfo
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.databinding.ActivityMainBinding
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.storage.Backup
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.about.CrashLogsDialog
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume

/**
 * 主界面
 */
class MainActivity : VMBaseActivity<ActivityMainBinding, MainViewModel>() {

    override val binding by viewBinding(ActivityMainBinding::inflate)
    override val viewModel by viewModels<MainViewModel>()
    private var exitTime = 0L
    private val initialPages = mainPages()
    internal var pages = initialPages.drop(1)
        private set
    internal var selectedPage = pages[initialPages.first()]
        private set
    internal var pendingBooks = 0
        private set
    private val navigation get() = supportFragmentManager.findFragmentById(R.id.main_pane) as? MainPane

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        savedInstanceState?.getInt("selectedPage", selectedPage)?.takeIf { it in pages }?.let {
            selectedPage = it
        }
        onBackPressedDispatcher.addCallback(this) {
            if (selectedPage != 0) {
                selectPage(0)
                return@addCallback
            }
            if (navigation?.shelf?.back() == true) return@addCallback
            if (System.currentTimeMillis() - exitTime > 2000L) {
                toastOnUi(R.string.double_click_exit)
                exitTime = System.currentTimeMillis()
            } else {
                if (BaseReadAloudService.pause) {
                    finish()
                } else {
                    moveTaskToBack(true)
                }
            }
        }
        if (navigation == null) {
            supportFragmentManager.beginTransaction().replace(R.id.main_pane, MainPane()).commitNow()
        }
    }

    override fun onPostCreate(savedInstanceState: Bundle?) {
        super.onPostCreate(savedInstanceState)
        lifecycleScope.launch {
            //隐私协议
            if (!privacyPolicy()) return@launch
            //版本更新
            upVersion()
            //设置本地密码
            setLocalPassword()
            notifyAppCrash()
            //备份同步
            backupSync()
            //自动更新书籍
            val isAutoRefreshedBook = savedInstanceState?.getBoolean("isAutoRefreshedBook") ?: false
            if (AppConfig.autoRefreshBook && !isAutoRefreshedBook) {
                binding.root.postDelayed(1000) {
                    viewModel.upAllBookToc()
                }
            }
            binding.root.postDelayed(3000) {
                viewModel.postLoad()
            }
        }
    }

    internal fun selectPage(id: Int) {
        if (id !in pages || id == selectedPage) return
        selectedPage = id
        navigation?.update()
    }

    /**
     * 用户隐私与协议
     */
    private suspend fun privacyPolicy(): Boolean = suspendCancellableCoroutine sc@{ block ->
        if (LocalConfig.privacyPolicyOk) {
            block.resume(true)
            return@sc
        }
        val policy = assets.open("privacyPolicy.md").bufferedReader().use { it.readText() }
        readerConfirmation(R.string.privacy_policy, policy, R.string.agree, R.string.refuse) { accepted ->
            if (block.isActive) {
                if (accepted == true) LocalConfig.privacyPolicyOk = true else finish()
                block.resume(accepted == true)
            }
        }
    }

    /**
     * 版本更新日志
     */
    private suspend fun upVersion() = suspendCancellableCoroutine sc@{ block ->
        if (LocalConfig.versionCode == appInfo.versionCode) {
            block.resume(null)
            return@sc
        }
        LocalConfig.versionCode = appInfo.versionCode
        if (LocalConfig.isFirstOpenApp) {
            val help = assets.open("web/help/md/appHelp.md").bufferedReader().use { it.readText() }
            val dialog = TextDialog(getString(R.string.help), help, TextDialog.Mode.MD)
            dialog.setOnDismissListener {
                block.resume(null)
            }
            showDialogFragment(dialog)
        } else if (!BuildConfig.DEBUG) {
            val log = assets.open("updateLog.md").bufferedReader().use { it.readText() }
            val dialog = TextDialog(getString(R.string.update_log), log, TextDialog.Mode.MD)
            dialog.setOnDismissListener {
                block.resume(null)
            }
            showDialogFragment(dialog)
        } else {
            block.resume(null)
        }
    }

    /**
     * 设置本地密码
     */
    private suspend fun setLocalPassword() {
        if (LocalConfig.password != null) return
        suspendCancellableCoroutine<Unit> { block ->
            TextPrompt(
                R.string.set_local_password, "password", message = getString(R.string.set_local_password_summary),
                onCancel = { LocalConfig.password = "" },
                onDismiss = { if (block.isActive) block.resume(Unit) }
            ) { password, _ -> LocalConfig.password = password }.show(this)
        }
    }

    private fun notifyAppCrash() {
        if (!LocalConfig.appCrash || BuildConfig.DEBUG) {
            return
        }
        LocalConfig.appCrash = false
        readerConfirmation(R.string.draw, "检测到阅读发生了崩溃，是否打开崩溃日志以便报告问题？", R.string.yes) {
            if (it == true) showDialogFragment<CrashLogsDialog>()
        }
    }

    /**
     * 备份同步
     */
    private fun backupSync() {
        if (!AppConfig.autoCheckNewBackup) {
            return
        }
        lifecycleScope.launch {
            val lastBackupFile =
                withContext(IO) { AppWebDav.lastBackUp().getOrNull() } ?: return@launch
            if (lastBackupFile.lastModify - LocalConfig.lastBackup > DateUtils.MINUTE_IN_MILLIS) {
                LocalConfig.lastBackup = lastBackupFile.lastModify
                readerConfirmation(R.string.restore, getString(R.string.webdav_after_local_restore_confirm),
                    negative = android.R.string.cancel) { restore ->
                    if (restore == true) viewModel.restoreWebDav(lastBackupFile.displayName)
                }
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putInt("selectedPage", selectedPage)
        super.onSaveInstanceState(outState)
        if (AppConfig.autoRefreshBook) {
            outState.putBoolean("isAutoRefreshedBook", true)
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        Coroutine.async {
            BookHelp.clearInvalidCache()
        }
        if (!BuildConfig.DEBUG) {
            Backup.autoBack(this)
        }
    }

    override fun observeLiveBus() {
        viewModel.onUpBooksLiveData.observe(this) {
            pendingBooks = it
            navigation?.publish()
        }
        observeEvent<String>(EventBus.RECREATE) { recreate() }
        observeEvent<Boolean>(EventBus.NOTIFY_MAIN) { showMy ->
            pages = mainPages().drop(1)
            selectedPage = if (showMy) pages.last() else selectedPage.takeIf { it in pages } ?: 0
            navigation?.update()
        }
    }
}
