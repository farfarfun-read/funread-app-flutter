package com.farfarfun.funread.help.storage

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import android.util.AtomicFile
import java.io.File
import java.io.FileNotFoundException
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject

/**
 * 备份配置
 */
@Suppress("ConstPropertyName")
object BackupConfig {

    private val file = AtomicFile(File(appCtx.filesDir, "restoreIgnore.json"))
    val ignoreConfig: HashMap<String, Boolean> by lazy {
        val json = try {
            file.openRead().bufferedReader().use { it.readText() }
        } catch (e: FileNotFoundException) {
            if (file.baseFile.exists()) throw e
            ""
        }
        if (json.isBlank()) hashMapOf()
        else GSON.fromJsonObject<HashMap<String, Boolean>>(json).getOrThrow()
    }

    private const val readConfigKey = "readConfig"
    private const val themeConfigKey = "themeConfig"
    private const val coverConfigKey = "coverConfig"
    private const val localBookKey = "localBook"

    //配置忽略key
    val ignoreKeys = arrayOf(
        readConfigKey,
        PreferKey.themeMode,
        themeConfigKey,
        coverConfigKey,
        PreferKey.bookshelfLayout,
        PreferKey.showRss,
        PreferKey.threadCount,
        localBookKey
    )

    //配置忽略标题
    val ignoreTitle = arrayOf(
        appCtx.getString(R.string.read_config),
        appCtx.getString(R.string.theme_mode),
        appCtx.getString(R.string.theme_config),
        appCtx.getString(R.string.cover_config),
        appCtx.getString(R.string.bookshelf_layout),
        appCtx.getString(R.string.show_rss),
        appCtx.getString(R.string.thread_count),
        appCtx.getString(R.string.local_book)
    )

    @Synchronized
    internal fun snapshot() = BackupPolicy(ignoreConfig.toMap())

    @Synchronized
    fun setIgnored(index: Int, value: Boolean) {
        val key = ignoreKeys[index]
        val updated = ignoreConfig + (key to value)
        val bytes = GSON.toJson(updated).toByteArray()
        val stream = file.startWrite()
        try {
            stream.write(bytes)
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
        check(file.readFully().contentEquals(bytes)) { "restoreIgnore.json" }
        ignoreConfig[key] = value
    }
}
