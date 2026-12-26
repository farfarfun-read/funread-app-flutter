package com.farfarfun.funread.ui.about

import com.farfarfun.funread.appCtx
import android.net.Uri
import androidx.annotation.StringRes
import androidx.fragment.app.DialogFragment
import androidx.fragment.app.FragmentManager
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.CrashHandler
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.update.AppUpdate
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.ui.widget.dialog.WaitDialog
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.api.packFiles
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.createFolderIfNotExist
import com.farfarfun.funread.utils.delete
import com.farfarfun.funread.utils.externalCache
import com.farfarfun.funread.utils.find
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.openInputStream
import com.farfarfun.funread.utils.openOutputStream
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.sendMail
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.delay
import java.io.File

internal class AboutActions(
    private val host: AboutActivity,
    private val manager: FragmentManager = host.supportFragmentManager
) {
    private fun showDialogFragment(dialog: DialogFragment) {
        dialog.show(manager, dialog::class.simpleName)
    }

    private val waitDialog by lazy {
        WaitDialog(host)
    }

    private var checkingUpdate = false

    fun perform(key: String?) {
        when (key) {
            "project_home" -> openUrl(R.string.project_home_url)
            "releases_page" -> openUrl(R.string.releases_page_url)
            "contributors" -> openUrl(R.string.contributors_url)
            "update_log" -> showUpdateLog()
            "check_update" -> checkUpdate()
            "mail" -> host.sendMail(host.getString(R.string.email))
            "license" -> showMdFile(host.getString(R.string.license), "LICENSE.md")
            "disclaimer" -> showMdFile(host.getString(R.string.disclaimer), "disclaimer.md")
            "privacyPolicy" -> showMdFile(host.getString(R.string.privacy_policy), "privacyPolicy.md")
            "crashLog" -> showDialogFragment(CrashLogsDialog())
            "saveLog" -> saveLog()
            "createHeapDump" -> createHeapDump()
        }
    }

    private fun openUrl(@StringRes addressID: Int) {
        host.openUrl(host.getString(addressID))
    }

    internal fun showUpdateLog() {
        showMdFile(host.getString(R.string.update_log), "updateLog.md")
    }

    /**
     * 显示md文件
     */
    private fun showMdFile(title: String, fileName: String) {
        val mdText = String(host.assets.open(fileName).readBytes())
        showDialogFragment(TextDialog(title, mdText, TextDialog.Mode.MD))
    }

    /**
     * 检测更新
     */
    internal fun checkUpdate() {
        if (checkingUpdate) return
        checkingUpdate = true
        host.setCheckingUpdate(true)
        waitDialog.show()
        AppUpdate.gitHubUpdate?.run {
            check(host.lifecycleScope)
                .onSuccess {
                    showDialogFragment(
                        UpdateDialog(it)
                    )
                }.onError {
                    appCtx.toastOnUi("${host.getString(R.string.check_update)}\n${it.localizedMessage}")
                }.onFinally {
                    checkingUpdate = false
                    host.setCheckingUpdate(false)
                    waitDialog.dismiss()
                }
        } ?: run {
            checkingUpdate = false
            host.setCheckingUpdate(false)
            waitDialog.dismiss()
        }
    }

    private fun saveLog() {
        Coroutine.async {
            val backupPath = AppConfig.backupPath ?: let {
                appCtx.toastOnUi("未设置备份目录")
                return@async
            }
            if (!AppConfig.recordLog) {
                appCtx.toastOnUi("未开启日志记录，请去其他设置里打开记录日志")
                delay(3000)
            }
            val doc = FileDoc.fromUri(Uri.parse(backupPath), true)
            copyLogs(doc)
            copyHeapDump(doc)
            appCtx.toastOnUi("已保存至备份目录")
        }.onError {
            AppLog.put("保存日志出错\n${it.localizedMessage}", it, true)
        }
    }

    private fun createHeapDump() {
        Coroutine.async {
            val backupPath = AppConfig.backupPath ?: let {
                appCtx.toastOnUi("未设置备份目录")
                return@async
            }
            if (!AppConfig.recordHeapDump) {
                appCtx.toastOnUi("未开启堆转储记录，请去其他设置里打开记录堆转储")
                delay(3000)
            }
            appCtx.toastOnUi("开始创建堆转储")
            System.gc()
            CrashHandler.doHeapDump(true)
            val doc = FileDoc.fromUri(Uri.parse(backupPath), true)
            if (!copyHeapDump(doc)) {
                appCtx.toastOnUi("未找到堆转储文件")
            } else {
                appCtx.toastOnUi("已保存至备份目录")
            }
        }.onError {
            AppLog.put("保存堆转储失败\n${it.localizedMessage}", it)
        }
    }

    private fun copyLogs(doc: FileDoc) {
        val cacheDir = appCtx.externalCache
        val logFiles = File(cacheDir, "logs")
        val crashFiles = File(cacheDir, "crash")
        val logcatFile = File(cacheDir, "logcat.txt")

        dumpLogcat(logcatFile)

        val archive = File(cacheDir, "logs-${java.util.UUID.randomUUID()}.zip")
        try {
            packFiles(archive, listOf(logFiles, crashFiles, logcatFile).filter(File::exists))
            doc.find("logs.zip")?.delete()
            archive.inputStream().use { input ->
                doc.createFileIfNotExist("logs.zip").openOutputStream().getOrThrow()
                    .use { input.copyTo(it) }
            }
        } finally {
            archive.delete()
        }
    }

    private fun copyHeapDump(doc: FileDoc): Boolean {
        val heapFile = FileDoc.fromFile(File(appCtx.externalCache, "heapDump")).list()
            ?.firstOrNull() ?: return false
        doc.find("heapDump")?.delete()
        val heapDumpDoc = doc.createFolderIfNotExist("heapDump")
        heapFile.openInputStream().getOrNull()?.use { input ->
            heapDumpDoc.createFileIfNotExist(heapFile.name).openOutputStream().getOrNull()
                ?.use {
                    input.copyTo(it)
                }
        }
        return true
    }

    private fun dumpLogcat(file: File) {
        try {
            val process = Runtime.getRuntime().exec("logcat -d")
            file.outputStream().use {
                process.inputStream.copyTo(it)
            }
        } catch (e: Exception) {
            AppLog.put("保存Logcat失败\n$e", e)
        }
    }

}
