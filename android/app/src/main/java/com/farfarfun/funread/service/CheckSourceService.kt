package com.farfarfun.funread.service

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.app.NotificationManager
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.SourceValidation
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.ui.book.source.manage.BookSourceActivity
import com.farfarfun.funread.utils.activityPendingIntent
import com.farfarfun.funread.utils.onEachParallel
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.servicePendingIntent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Job
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.isActive
import kotlinx.coroutines.flow.asFlow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

/**
 * 校验书源
 */
class CheckSourceService : BaseService() {
    private val threadCount = AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD)
    private var notificationMsg = appCtx.getString(R.string.service_starting)
    private var checkJob: Job? = null
    private var originSize = 0
    private var finishCount = 0

    private val notificationBuilder by lazy {
        NotificationCompat.Builder(this, AppConst.channelIdReadAloud)
            .setSmallIcon(R.drawable.ic_network_check)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentTitle(getString(R.string.check_book_source))
            .setContentIntent(
                activityPendingIntent<BookSourceActivity>("activity")
            )
            .addAction(
                R.drawable.ic_stop_black_24dp,
                getString(R.string.cancel),
                servicePendingIntent<CheckSourceService>(IntentAction.stop)
            )
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            IntentAction.start -> {
                val batch = IntentData.get<SourceValidation>(intent.getStringExtra("batch"))
                if (batch != null) check(batch) else if (checkJob?.isActive != true) stopSelf()
            }
            IntentAction.resume -> if (checkJob?.isActive == true) upNotification() else stopSelf()
            IntentAction.stop -> {
                checkJob?.cancel()
                stopSelf()
            }
        }
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onDestroy() {
        super.onDestroy()
        Debug.finishChecking()
        postEvent(EventBus.CHECK_SOURCE_DONE, 0)
        appCtx.requireSystemService<NotificationManager>().cancel(NotificationId.CheckSourceService)
    }

    private fun check(batch: SourceValidation) {
        if (checkJob?.isActive == true) {
            toastOnUi("已有书源在校验,等完成后再试")
            return
        }
        originSize = batch.rows.size
        finishCount = 0
        notificationMsg = getString(R.string.progress_show, "", 0, originSize)
        upNotification()
        checkJob = lifecycleScope.launch {
            try {
                batch.rows.asFlow().onEachParallel(threadCount) { batch.validate(it) }
                    .flowOn(Dispatchers.IO).collect {
                        finishCount++
                        notificationMsg = getString(R.string.progress_show, it.bookSourceName, finishCount, originSize)
                        upNotification()
                    }
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("校验书源失败", e, true)
            } finally {
                if (isActive) stopSelf()
            }
        }
    }

    private fun upNotification() {
        notificationBuilder.setContentText(notificationMsg)
        notificationBuilder.setProgress(originSize, finishCount, false)
        postEvent(EventBus.CHECK_SOURCE, notificationMsg)
        appCtx.requireSystemService<NotificationManager>().notify(NotificationId.CheckSourceService, notificationBuilder.build())
    }

    /**
     * 更新通知
     */
    override fun startForegroundNotification() {
        notificationBuilder.setContentText(notificationMsg)
        notificationBuilder.setProgress(originSize, finishCount, false)
        postEvent(EventBus.CHECK_SOURCE, notificationMsg)
        startDataSyncForeground(NotificationId.CheckSourceService, notificationBuilder.build())
    }

}
