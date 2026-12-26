package com.farfarfun.funread.service

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.app.NotificationManager
import android.content.pm.ServiceInfo
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

// Session state and artwork are updated on the main thread. Coalesce callbacks before posting
// so a slower notification for the previous chapter cannot replace the current controls.
internal class PlaybackNotification(
    private val service: LifecycleService,
    private val id: Int,
    private val label: Int,
    private val build: () -> NotificationCompat.Builder
) {
    private var pending: Job? = null
    private var closed = false

    fun start(title: String, subtitle: String) {
        if (closed) return
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0
        try {
            val placeholder = NotificationCompat.Builder(service, AppConst.channelIdReadAloud)
                .setSmallIcon(R.drawable.ic_volume_up)
                .setSubText(service.getString(label))
                .setContentTitle(title)
                .setContentText(subtitle)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .build()
            ServiceCompat.startForeground(service, id, placeholder, type)
            refresh()
        } catch (error: Exception) {
            AppLog.put("创建播放通知出错", error, true)
            service.stopSelf()
        }
    }

    @Synchronized
    fun refresh() {
        if (closed) return
        pending?.cancel()
        pending = service.lifecycleScope.launch(Main) {
            try {
                appCtx.requireSystemService<NotificationManager>().notify(id, build().build())
            } catch (error: Exception) {
                AppLog.put("更新播放通知出错", error, true)
            }
        }
    }

    @Synchronized
    fun close() {
        closed = true
        pending?.cancel()
        pending = null
        appCtx.requireSystemService<NotificationManager>().cancel(id)
    }
}
