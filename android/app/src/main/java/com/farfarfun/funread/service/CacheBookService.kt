package com.farfarfun.funread.service

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.app.NotificationManager
import android.content.Intent
import androidx.core.app.NotificationCompat
import com.farfarfun.funread.api.CacheRequests
import kotlinx.coroutines.withContext
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.ui.book.cache.CacheActivity
import com.farfarfun.funread.utils.activityPendingIntent
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.servicePendingIntent
import kotlinx.coroutines.Job
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.util.concurrent.Executors

/**
 * 缓存书籍服务
 */
class CacheBookService : BaseService() {

    companion object {
        var isRun = false
            private set
    }

    private val cachePool = Executors.newFixedThreadPool(
        AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD)
    ).asCoroutineDispatcher()
    private var downloadJob: Job? = null
    private var latestStartId = 0
    private var notificationContent = appCtx.getString(R.string.service_starting)
    private val requests by lazy { CacheRequests(lifecycleScope, ::updateDownloads) }
    private val notificationBuilder by lazy {
        val builder = NotificationCompat.Builder(this, AppConst.channelIdDownload)
            .setSmallIcon(R.drawable.ic_download)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentTitle(getString(R.string.offline_cache))
            .setContentIntent(activityPendingIntent<CacheActivity>("cacheActivity"))
        builder.addAction(
            R.drawable.ic_stop_black_24dp,
            getString(R.string.cancel),
            servicePendingIntent<CacheBookService>(IntentAction.stop)
        )
        builder.setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
    }

    override fun onCreate() {
        super.onCreate()
        isRun = true
        lifecycleScope.launch {
            while (isActive) {
                delay(1000)
                notificationContent = CacheBook.downloadSummary
                upCacheBookNotification()
                postEvent(EventBus.UP_DOWNLOAD, "")
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        latestStartId = startId
        val url = intent?.getStringExtra("bookUrl")
        when (intent?.action) {
            IntentAction.start -> if (url != null) {
                requests.start(url, intent.getIntExtra("start", 0), intent.getIntExtra("end", 0))
            } else updateDownloads()
            IntentAction.remove -> if (url != null) requests.remove(url) else updateDownloads()
            IntentAction.stop -> {
                requests.cancel()
                downloadJob?.cancel()
                CacheBook.close()
                stopSelfResult(latestStartId)
            }
            else -> updateDownloads()
        }
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onDestroy() {
        isRun = false
        requests.cancel()
        downloadJob?.cancel()
        cachePool.close()
        CacheBook.close()
        super.onDestroy()
        postEvent(EventBus.UP_DOWNLOAD, "")
    }

    private fun updateDownloads() {
        postEvent(EventBus.UP_DOWNLOAD, "")
        if (downloadJob?.isActive == true) return
        if (CacheBook.cacheBookMap.isEmpty()) {
            if (!requests.loading) stopSelfResult(latestStartId)
            return
        }
        notificationContent = CacheBook.downloadSummary
        upCacheBookNotification()
        downloadJob = lifecycleScope.launch {
            withContext(cachePool) { CacheBook.startProcessJob(cachePool) }
            downloadJob = null
            updateDownloads()
        }
    }

    private fun upCacheBookNotification() {
        notificationBuilder.setContentText(notificationContent)
        val notification = notificationBuilder.build()
        appCtx.requireSystemService<NotificationManager>().notify(NotificationId.CacheBookService, notification)
    }

    /**
     * 更新通知
     */
    override fun startForegroundNotification() {
        notificationBuilder.setContentText(notificationContent)
        val notification = notificationBuilder.build()
        startDataSyncForeground(NotificationId.CacheBookService, notification)
    }

}
