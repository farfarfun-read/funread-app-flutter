package com.farfarfun.funread.service

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.app.NotificationManager
import com.farfarfun.funread.api.ExportConfig
import com.farfarfun.funread.api.exportBook
import android.annotation.SuppressLint
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.ui.book.cache.CacheActivity
import com.farfarfun.funread.utils.activityPendingIntent
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.servicePendingIntent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.ConcurrentHashMap

/**
 * 导出书籍服务
 */
class ExportBookService : BaseService() {

    companion object {
        val exportProgress = ConcurrentHashMap<String, Int>()
        val exportMsg = ConcurrentHashMap<String, String>()
    }

    private val groupKey = "${appCtx.packageName}.exportBook"
    private val waitExportBooks = linkedMapOf<String, ExportConfig>()
    private var exportJob: Job? = null
    private var latestStartId = 0
    private var notificationContentText = appCtx.getString(R.string.service_starting)


    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        latestStartId = startId
        when (intent?.action) {
            IntentAction.start -> kotlin.runCatching {
                val bookUrl = intent.getStringExtra("bookUrl")!!
                if (!exportProgress.containsKey(bookUrl)) {
                    val exportConfig = ExportConfig(
                        path = intent.getStringExtra("exportPath")!!,
                        type = intent.getStringExtra("exportType")!!,
                        epubSize = intent.getIntExtra("epubSize", 1),
                        epubScope = intent.getStringExtra("epubScope")
                    )
                    waitExportBooks[bookUrl] = exportConfig
                    exportMsg[bookUrl] = getString(R.string.export_wait)
                    postEvent(EventBus.EXPORT_BOOK, bookUrl)
                    export()
                }
            }.onFailure {
                toastOnUi(it.localizedMessage)
                if (exportJob?.isActive != true) stopSelfResult(startId)
            }

            IntentAction.stop -> {
                exportJob?.cancel()
                appCtx.requireSystemService<NotificationManager>().cancel(NotificationId.ExportBook)
                stopSelf()
            }
        }
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onDestroy() {
        super.onDestroy()
        exportProgress.clear()
        exportMsg.clear()
        waitExportBooks.keys.forEach {
            postEvent(EventBus.EXPORT_BOOK, it)
        }
    }

    @SuppressLint("MissingPermission")
    override fun startForegroundNotification() {
        val notification = NotificationCompat.Builder(this, AppConst.channelIdDownload)
            .setSmallIcon(R.drawable.ic_export)
            .setSubText(getString(R.string.export_book))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setGroup(groupKey)
            .setGroupSummary(true)
        startDataSyncForeground(NotificationId.ExportBookService, notification.build())
    }

    private fun upExportNotification(finish: Boolean = false) {
        val notification = NotificationCompat.Builder(this, AppConst.channelIdDownload)
            .setSmallIcon(R.drawable.ic_export)
            .setSubText(getString(R.string.export_book))
            .setContentIntent(activityPendingIntent<CacheActivity>("cacheActivity"))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentText(notificationContentText)
            .setDeleteIntent(servicePendingIntent<ExportBookService>(IntentAction.stop))
            .setGroup(groupKey)
            .setOnlyAlertOnce(true)
        if (!finish) {
            notification.setOngoing(true)
            notification.addAction(
                R.drawable.ic_stop_black_24dp,
                getString(R.string.cancel),
                servicePendingIntent<ExportBookService>(IntentAction.stop)
            )
        }
        appCtx.requireSystemService<NotificationManager>().notify(NotificationId.ExportBook, notification.build())
    }

    private fun export() {
        if (exportJob?.isActive == true) {
            return
        }
        // Serialize dequeue and shutdown with onStartCommand. Only file and database work leaves main.
        exportJob = lifecycleScope.launch {
            while (isActive) {
                val (bookUrl, exportConfig) = waitExportBooks.entries.firstOrNull() ?: let {
                    notificationContentText = "导出完成"
                    upExportNotification(true)
                    stopSelfResult(latestStartId)
                    return@launch
                }
                exportProgress[bookUrl] = 0
                waitExportBooks.remove(bookUrl)
                val remaining = waitExportBooks.size
                var bookName = bookUrl
                var exportUrl = bookUrl
                try {
                    withContext(IO) {
                        exportBook(bookUrl, exportConfig, started = { book ->
                            bookName = book.name
                            exportUrl = book.bookUrl
                            exportMsg.remove(bookUrl)
                            exportProgress[exportUrl] = 0
                            postEvent(EventBus.EXPORT_BOOK, exportUrl)
                            notificationContentText = getString(
                                R.string.export_book_notification_content, book.name, remaining
                            )
                            upExportNotification()
                        }) { index ->
                            exportProgress[exportUrl] = index
                            postEvent(EventBus.EXPORT_BOOK, exportUrl)
                        }
                        exportMsg[exportUrl] = getString(R.string.export_success)
                    }
                } catch (e: Throwable) {
                    ensureActive()
                    exportMsg[exportUrl] = e.localizedMessage ?: "ERROR"
                    AppLog.put("导出书籍<$bookName>出错", e)
                } finally {
                    for (url in setOf(bookUrl, exportUrl)) {
                        exportProgress.remove(url)
                        postEvent(EventBus.EXPORT_BOOK, url)
                    }
                }
            }
        }
    }
}
