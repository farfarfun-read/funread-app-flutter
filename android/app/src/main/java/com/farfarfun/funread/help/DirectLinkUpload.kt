package com.farfarfun.funread.help

import com.farfarfun.funread.appCtx
import androidx.annotation.Keep
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule.Companion.setCoroutineContext
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.api.packBytes
import com.farfarfun.funread.api.packFiles
import com.farfarfun.funread.utils.externalCache
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import java.io.File
import kotlin.coroutines.coroutineContext

@Suppress("MemberVisibilityCanBePrivate")
object DirectLinkUpload {

    const val ruleFileName = "directLinkUploadRule.json"

    @Throws(NoStackTraceException::class)
    suspend fun upLoad(
        fileName: String,
        file: Any,
        contentType: String,
        rule: Rule = getRule()
    ): String {
        val url = rule.uploadUrl
        if (url.isBlank()) {
            throw NoStackTraceException("上传url未配置")
        }
        val downloadUrlRule = rule.downloadUrlRule
        if (downloadUrlRule.isBlank()) {
            throw NoStackTraceException("下载地址规则未配置")
        }
        var mFileName = fileName
        var mFile = file
        var mContentType = contentType
        if (rule.compress && contentType != "application/zip") {
            mFileName = "$fileName.zip"
            mContentType = "application/zip"
            mFile = when (file) {
                is File -> {
                    val dir = File(appCtx.externalCache, "upload")
                    check(dir.isDirectory || dir.mkdirs())
                    val zipFile = File(dir, "upload-${java.util.UUID.randomUUID()}.zip")
                    try {
                        packFiles(zipFile, listOf(file))
                        zipFile
                    } catch (error: Exception) {
                        zipFile.delete()
                        throw error
                    }
                }

                is ByteArray -> packBytes(fileName, file)
                is String -> packBytes(fileName, file.toByteArray())
                else -> packBytes(fileName, GSON.toJson(file).toByteArray())
            }
        }
        val res = try {
            AnalyzeUrl(url).upload(mFileName, mFile, mContentType)
        } finally {
            if (mFile is File && mFile !== file) mFile.delete()
        }
        val analyzeRule = AnalyzeRule().setContent(res.body, res.url)
            .setCoroutineContext(coroutineContext)
        val downloadUrl = analyzeRule.getString(downloadUrlRule)
        if (downloadUrl.isBlank()) {
            throw NoStackTraceException("上传失败,${res.body}")
        }
        return downloadUrl
    }

    val defaultRules: List<Rule> by lazy {
        val json = String(
            appCtx.assets.open("defaultData${File.separator}directLinkUpload.json")
                .readBytes()
        )
        GSON.fromJsonArray<Rule>(json).getOrThrow()
    }

    fun getRule(): Rule {
        return getConfig() ?: defaultRules[0]
    }

    fun getConfig(): Rule? {
        val json = ACache.get(cacheDir = false).getAsString(ruleFileName)
        return GSON.fromJsonObject<Rule>(json).getOrNull()
    }

    fun putConfig(rule: Rule) {
        ACache.get(cacheDir = false).put(ruleFileName, GSON.toJson(rule))
    }

    fun delConfig() {
        ACache.get(cacheDir = false).remove(ruleFileName)
    }

    fun getSummary(): String {
        return getRule().summary
    }

    @Keep
    data class Rule(
        var uploadUrl: String, //创建分享链接
        var downloadUrlRule: String, //下载链接规则
        var summary: String, //注释
        var compress: Boolean = false, //是否压缩
    ) {

        override fun toString(): String {
            return summary
        }

    }

}
