package com.farfarfun.funread.ui.association

import android.app.Application
import androidx.core.net.toUri
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.http.decompressed
import com.farfarfun.funread.help.http.newCallResponseBody
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.help.http.text
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.externalCache
import okhttp3.MediaType.Companion.toMediaType
import splitties.init.appCtx

class OnLineImportViewModel(app: Application) : BaseAssociationViewModel(app) {

    fun getText(url: String, success: (text: String) -> Unit) {
        execute {
            okHttpClient.newCallResponseBody {
                if (url.endsWith("#requestWithoutUA")) {
                    url(url.substringBeforeLast("#requestWithoutUA"))
                    header(AppConst.UA_NAME, "null")
                } else {
                    url(url)
                }
            }.decompressed().text("utf-8")
        }.onSuccess {
            success.invoke(it)
        }.onError {
            errorLive.postValue(
                it.localizedMessage ?: context.getString(R.string.unknown_error)
            )
        }
    }

    fun getBytes(url: String, success: (bytes: ByteArray) -> Unit) {
        execute {
            okHttpClient.newCallResponseBody {
                if (url.endsWith("#requestWithoutUA")) {
                    url(url.substringBeforeLast("#requestWithoutUA"))
                    header(AppConst.UA_NAME, "null")
                } else {
                    url(url)
                }
            }.bytes()
        }.onSuccess {
            success.invoke(it)
        }.onError {
            errorLive.postValue(
                it.localizedMessage ?: context.getString(R.string.unknown_error)
            )
        }
    }

    fun importReadConfig(bytes: ByteArray, finally: (title: String, msg: String) -> Unit) {
        execute {
            val config = ReadBookConfig.import(bytes)
            val existingIndex = ReadBookConfig.configList.indexOfFirst { it.name == config.name }
            if (existingIndex >= 0) {
                ReadBookConfig.configList[existingIndex] = config
            } else {
                ReadBookConfig.configList.add(config)
            }
            config.name
        }.onSuccess {
            finally.invoke(context.getString(R.string.success), "导入排版成功")
        }.onError {
            finally.invoke(
                context.getString(R.string.error),
                it.localizedMessage ?: context.getString(R.string.unknown_error)
            )
        }
    }

    fun determineType(url: String, finally: (title: String, msg: String) -> Unit) {
        execute {
            val rs = okHttpClient.newCallResponseBody {
                if (url.endsWith("#requestWithoutUA")) {
                    url(url.substringBeforeLast("#requestWithoutUA"))
                    header(AppConst.UA_NAME, "null")
                } else {
                    url(url)
                }
            }
            when (rs.contentType()) {
                "application/zip".toMediaType(),
                "application/octet-stream".toMediaType() -> {
                    importReadConfig(rs.bytes(), finally)
                }
                else -> {
                    val maxBytes = 20L * 1024 * 1024
                    val file = FileUtils.createFileIfNotExist(
                        appCtx.externalCache,
                        "download",
                        "scheme_import_cache.json"
                    )
                    rs.byteStream().use { inputStream ->
                        file.outputStream().use { out ->
                            val buffer = ByteArray(8192)
                            var total = 0L
                            var read: Int
                            while (inputStream.read(buffer).also { read = it } != -1) {
                                total += read
                                if (total > maxBytes) {
                                    throw IllegalStateException("导入文件过大（超过 20MB 限制）")
                                }
                                out.write(buffer, 0, read)
                            }
                        }
                    }
                    importJson(file.toUri())
                }
            }
        }
    }

}