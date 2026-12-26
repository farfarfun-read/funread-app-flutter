package com.farfarfun.funread.help.storage

import com.farfarfun.funread.appCtx
import android.content.Context
import android.net.Uri
import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.R
import com.farfarfun.funread.api.BackupRecords
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.DirectLinkUpload
import com.farfarfun.funread.help.LauncherIconHelp
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.GSONStrict
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStream
import com.farfarfun.funread.api.unpackBackup
import kotlin.coroutines.CoroutineContext

object Restore {
    suspend fun restore(context: Context, uri: Uri) {
        try {
            restoreArchive {
                if (uri.isContentScheme()) checkNotNull(context.contentResolver.openInputStream(uri))
                else File(requireNotNull(uri.path)).inputStream()
            }
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            appCtx.toastOnUi("恢复备份出错\n${error.localizedMessage}")
            AppLog.put("恢复备份出错\n${error.localizedMessage}", error)
        }
    }

    internal suspend fun restoreArchive(open: suspend () -> InputStream) = withContext(IO) {
        Backup.mutex.withLock {
            Backup.clearStartupCache()
            val dir = File(Backup.backupPath)
            val archive = File.createTempFile("restore-", ".zip", appCtx.cacheDir)
            try {
                open().use { input -> archive.outputStream().use { input.copyTo(it) } }
                ensureActive()
                check(dir.deleteRecursively() && dir.mkdirs())
                unpackBackup(archive, dir, currentCoroutineContext())
                applyBackup(dir, currentCoroutineContext())
                LocalConfig.lastBackup = System.currentTimeMillis()
            } finally {
                archive.delete()
            }
        }
        withContext(Main) {
            if (!BuildConfig.DEBUG) LauncherIconHelp.changeIcon(appCtx.getPrefString(PreferKey.launcherIcon))
            ThemeConfig.applyDayNight(appCtx)
            appCtx.toastOnUi(R.string.restore_success)
        }
    }

    internal fun applyBackup(dir: File, context: CoroutineContext) {
        context.ensureActive()
        val policy = BackupConfig.snapshot()
        val aes = BackupAES()
        val preferences = File(dir, "config.xml").readPreferences(policy, aes)
        fun json(name: String) = File(dir, name).takeIf { it.isFile }?.readText()
        val themes = json(ThemeConfig.configFileName)?.let {
            GSONStrict.fromJsonArray<ThemeConfig.Config>(it).getOrThrow().also { list ->
                require(list.all(ThemeConfig::validateConfig)) { "主题颜色格式不对" }
            }
        }
        val layout = if (policy.ignoreReadConfig) null else json(ReadBookConfig.configFileName)?.let {
            GSONStrict.fromJsonArray<ReadBookConfig.Config>(it).getOrThrow()
        }
        val shared = if (policy.ignoreReadConfig) null else json(ReadBookConfig.shareConfigFileName)?.let {
            GSONStrict.fromJsonObject<ReadBookConfig.Config>(it).getOrThrow()
        }
        val link = json(DirectLinkUpload.ruleFileName)?.let {
            GSONStrict.fromJsonObject<DirectLinkUpload.Rule>(it).getOrThrow()
        }
        val cover = json(BookCover.configFileName)?.let {
            GSONStrict.fromJsonObject<BookCover.CoverRule>(it).getOrThrow()
        }

        BackupRecords(dir, context).restore(aes, policy)
        if (!themes.isNullOrEmpty()) ThemeConfig.importConfigs(themes)
        ReadBookConfig.restore(layout, shared)
        if (link != null) DirectLinkUpload.putConfig(link)
        if (cover != null) BookCover.saveCoverRule(cover)
        check(preferences.commit()) { "保存偏好设置失败" }
        ReadBookConfig.apply {
            comicStyleSelect = appCtx.getPrefInt(PreferKey.comicStyleSelect)
            readStyleSelect = appCtx.getPrefInt(PreferKey.readStyleSelect)
            shareLayout = appCtx.getPrefBoolean(PreferKey.shareLayout)
            hideStatusBar = appCtx.getPrefBoolean(PreferKey.hideStatusBar)
            hideNavigationBar = appCtx.getPrefBoolean(PreferKey.hideNavigationBar)
            autoReadSpeed = appCtx.getPrefInt(PreferKey.autoReadSpeed, 46)
        }
    }
}
