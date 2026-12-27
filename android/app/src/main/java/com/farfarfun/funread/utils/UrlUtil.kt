package com.farfarfun.funread.utils

import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder

object UrlUtil {

    fun getFileName(request: AnalyzeUrl): String? = runCatching {
        val url = URL(request.url)
        getFileNameFromPath(url) ?: getFileNameFromResponseHeader(url, request.headerMap)
    }.getOrNull()

    private fun getFileNameFromResponseHeader(url: URL, headers: Map<String, String>): String? {
        val conn = url.openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "HEAD"
            headers.forEach { (key, value) -> conn.setRequestProperty(key, value) }
            conn.instanceFollowRedirects = false
            conn.connect()
            if (AppConfig.recordLog || BuildConfig.DEBUG) {
                val lines = buildString {
                    conn.headerFields.forEach { (key, values) ->
                        values.forEach { append("$key: $it\n") }
                    }
                }
                AppLog.put("$url response header:\n$lines")
            }
            conn.getHeaderField("Content-Disposition")?.let { return dispositionName(it) }
            conn.getHeaderField("Location")?.let {
                return getFileNameFromPath(URL(URLDecoder.decode(it, "UTF-8")))
            }
            AppLog.put("Cannot obtain URL file name, enable recordLog for response header")
            return null
        } finally {
            conn.disconnect()
        }
    }

    internal fun dispositionName(raw: String): String? {
        val fields = NativeCore.dispositionNames(raw.toCharArray()) ?: return null
        val names = hashSetOf<String>()
        for (i in fields.indices step 2) {
            val charset = fields[i]
            val name = fields[i + 1]
            names.add(if (charset.isEmpty()) name else URLDecoder.decode(name, charset))
        }
        return names.firstOrNull()
    }

    private fun getFileNameFromPath(fileUrl: URL): String? {
        val path = fileUrl.path ?: return null
        val suffix = getSuffix(path, "")
        return if (suffix.isNotEmpty() && suffix != "php" && suffix != "html") {
            path.substringAfterLast("/")
        } else {
            AppLog.put("getFileNameFromPath: Unexpected file suffix: $suffix")
            null
        }
    }

    private val fileSuffixRegex = Regex("^[a-z\\d]+$", RegexOption.IGNORE_CASE)

    internal fun downloadType(raw: String) = checkNotNull(NativeCore.downloadType(raw.toCharArray())).concatToString()

    internal fun suffixOf(url: String) = checkNotNull(NativeCore.urlSuffix(url.toCharArray())).concatToString()

    /* 获取合法的文件后缀 */
    fun getSuffix(str: String, default: String? = null): String {
        val suffix = suffixOf(AnalyzeUrl.splitOptions(str).first)
        //检查截取的后缀字符是否合法 [a-zA-Z0-9]
        return if (suffix.length > 5 || !suffix.matches(fileSuffixRegex)) {
            if (default == null) {
                AppLog.put("Cannot find legal suffix:\n target: $str\n suffix: $suffix")
            }
            default ?: "ext"
        } else {
            suffix
        }
    }

}
