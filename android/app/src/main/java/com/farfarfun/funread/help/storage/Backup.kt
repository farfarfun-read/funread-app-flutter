package com.farfarfun.funread.help.storage

import android.content.Context
import com.farfarfun.funread.api.BackupRecords
import com.farfarfun.funread.api.publishExports
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.DirectLinkUpload
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.compress.ZipUtils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.getFile
import com.farfarfun.funread.utils.normalizeFileName
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import splitties.init.appCtx
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * 备份
 */
object Backup {

    val backupPath get() = File(appCtx.filesDir, "backup").path
    internal val mutex = Mutex()

    internal val backupFileNames by lazy {
        arrayOf(
            "bookshelf.json",
            "bookmark.json",
            "bookGroup.json",
            "bookSource.json",
            "rssSources.json",
            "rssStar.json",
            "replaceRule.json",
            "readRecord.json",
            "searchHistory.json",
            "sourceSub.json",
            "txtTocRule.json",
            "httpTTS.json",
            "keyboardAssists.json",
            "dictRule.json",
            "servers.json",
            DirectLinkUpload.ruleFileName,
            ReadBookConfig.configFileName,
            ReadBookConfig.shareConfigFileName,
            ThemeConfig.configFileName,
            BookCover.configFileName,
            "config.xml"
        )
    }

    private fun getNowZipFileName(): String {
        val backupDate = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault())
            .format(Date(System.currentTimeMillis()))
        val deviceName = AppConfig.webDavDeviceName
        return if (deviceName?.isNotBlank() == true) {
            "backup${backupDate}-${deviceName}.zip"
        } else {
            "backup${backupDate}.zip"
        }.normalizeFileName()
    }

    private fun shouldBackup(): Boolean {
        val lastBackup = LocalConfig.lastBackup
        return lastBackup + TimeUnit.DAYS.toMillis(1) < System.currentTimeMillis()
    }

    fun autoBack(context: Context) {
        if (shouldBackup()) {
            Coroutine.async {
                mutex.withLock {
                    if (shouldBackup()) {
                        val backupZipFileName = getNowZipFileName()
                        if (!AppWebDav.hasBackUp(backupZipFileName)) {
                            backup(context, AppConfig.backupPath)
                        } else {
                            LocalConfig.lastBackup = System.currentTimeMillis()
                        }
                    }
                }
            }.onError {
                AppLog.put("自动备份失败\n${it.localizedMessage}")
            }
        }
    }

    suspend fun backupLocked(context: Context, path: String?) {
        mutex.withLock {
            withContext(IO) {
                backup(context, path)
            }
        }
    }

    private suspend fun backup(context: Context, path: String?) {
        clearStartupCache()
        val policy = BackupConfig.snapshot()
        val aes = BackupAES()
        val dir = File(backupPath)
        val remoteName = getNowZipFileName()
        val archive = File(dir, if (AppConfig.onlyLatestBackup) "backup.zip" else remoteName)
        val destination = path?.takeIf { it.isNotBlank() } ?: context.externalFiles.path
        if (destination.startsWith('/')) {
            val folder = File(destination)
            check(folder.isDirectory || folder.mkdirs()) { "不能创建备份目录" }
            check(!folder.canonicalPath.startsWith(dir.canonicalPath + File.separator) &&
                folder.canonicalFile != dir.canonicalFile) { "备份目录不能是临时目录" }
        }
        check(dir.deleteRecursively() && dir.mkdirs())
        try {
            BackupRecords(dir, currentCoroutineContext()).save(aes)
            synchronized(ReadBookConfig) {
                File(dir, ReadBookConfig.configFileName).writeText(GSON.toJson(ReadBookConfig.configList))
                File(dir, ReadBookConfig.shareConfigFileName).writeText(GSON.toJson(ReadBookConfig.shareConfig))
            }
            synchronized(ThemeConfig) {
                File(dir, ThemeConfig.configFileName).writeText(GSON.toJson(ThemeConfig.configList))
            }
            DirectLinkUpload.getConfig()?.let { File(dir, DirectLinkUpload.ruleFileName).writeText(GSON.toJson(it)) }
            BookCover.getConfig()?.let { File(dir, BookCover.configFileName).writeText(GSON.toJson(it)) }
            File(dir, "config.xml").exportPreferences(policy, aes)
            currentCoroutineContext().ensureActive()
            val paths = backupFileNames.map { File(dir, it).path }
            check(ZipUtils.zipFiles(paths, archive.path)) { "生成备份失败" }
            publishExports(destination, listOf(archive), currentCoroutineContext()) {}
            LocalConfig.lastBackup = System.currentTimeMillis()
            try {
                AppWebDav.backUpWebDav(remoteName, archive)
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                AppLog.put("上传备份至webdav失败\n$e", e)
            }
        } finally {
            dir.deleteRecursively()
        }
        currentCoroutineContext().ensureActive()
        AppWebDav.upBgs(ReadBookConfig.getAllPicBgStr().map {
            if (it.contains(File.separator)) File(it) else appCtx.externalFiles.getFile("bg", it)
        }.toTypedArray())
    }

    private var startupCacheCleared = false

    // App startup and a user-initiated restore can race for the same scratch directory.
    @Synchronized
    fun clearStartupCache() {
        if (startupCacheCleared) return
        File(backupPath).deleteRecursively()
        File(appCtx.externalFiles, "tmp_backup.zip").delete()
        startupCacheCleared = true
    }
}
