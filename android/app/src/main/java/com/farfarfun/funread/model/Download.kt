package com.farfarfun.funread.model

import android.content.Context
import android.content.Intent
import android.os.Build
import android.webkit.URLUtil
import com.farfarfun.funread.R
import com.farfarfun.funread.api.downloadFile
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.service.DownloadService
import com.farfarfun.funread.utils.toastOnUi

object Download {
    fun guessFileName(context: Context, url: String?, disposition: String?): String? {
        val name = url?.let { runCatching { URLUtil.guessFileName(it, disposition, null) }.getOrNull() }
        val file = downloadFile(url, name)
        if (file == null) context.toastOnUi(R.string.download_error)
        return file?.name
    }

    fun start(context: Context, url: String?, fileName: String?): Boolean {
        val file = downloadFile(url, fileName)
        val started = file != null && runCatching {
            val intent = Intent(context, DownloadService::class.java)
                .setAction(IntentAction.start)
                .putExtra("url", file.url)
                .putExtra("fileName", file.name)
            val service = if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                else context.startService(intent)
            service != null
        }.onFailure { AppLog.put("启动下载服务失败", it) }.getOrDefault(false)
        if (!started) context.toastOnUi(R.string.download_error)
        return started
    }
}
