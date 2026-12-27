package com.farfarfun.funread.service

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.app.Notification
import android.app.PendingIntent
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.media.session.MediaSession
import android.app.NotificationManager
import android.content.pm.ServiceInfo
import android.os.Build
import androidx.core.app.ServiceCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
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
    private val build: () -> Notification
) {
    private var pending: Job? = null
    private var closed = false

    @Suppress("DEPRECATION")
    private fun builder(title: String, subtitle: String): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(service, AppConst.channelIdReadAloud)
            else Notification.Builder(service)
        return builder.setSmallIcon(R.drawable.ic_volume_up)
            .setSubText(service.getString(label))
            .setContentTitle(title)
            .setContentText(subtitle)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
    }

    fun controls(
        title: String, subtitle: String, cover: Bitmap, content: PendingIntent?,
        session: MediaSession.Token?, paused: Boolean, action: (String) -> PendingIntent?
    ): Notification {
        val speech = id == NotificationId.ReadAloudService
        val style = Notification.MediaStyle()
        if (speech) style.setShowActionsInCompactView(1, 2, 4) else style.setShowActionsInCompactView(0, 1, 2)
        if (session != null) style.setMediaSession(session)
        val builder = builder(title, subtitle).setContentIntent(content)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setLargeIcon(cover)
            .setStyle(style)
        fun add(icon: Int, name: Int, command: String) {
            builder.addAction(Notification.Action.Builder(
                Icon.createWithResource(service, icon), service.getString(name), action(command)
            ).build())
        }
        if (speech) {
            builder.setCategory(Notification.CATEGORY_TRANSPORT)
            if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            add(R.drawable.ic_skip_previous, R.string.previous_chapter, IntentAction.prev)
        }
        if (paused) add(R.drawable.ic_play_24dp, R.string.resume, IntentAction.resume)
        else add(R.drawable.ic_pause_24dp, R.string.pause, IntentAction.pause)
        add(R.drawable.ic_stop_black_24dp, R.string.stop, IntentAction.stop)
        if (speech) add(R.drawable.ic_skip_next, R.string.next_chapter, IntentAction.next)
        add(R.drawable.ic_time_add_24dp, R.string.set_timer, IntentAction.addTimer)
        return builder.build()
    }

    fun start(title: String, subtitle: String) {
        if (closed) return
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0
        try {
            val placeholder = builder(title, subtitle)
            if (Build.VERSION.SDK_INT >= 31) placeholder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            ServiceCompat.startForeground(service, id, placeholder.build(), type)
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
                appCtx.requireSystemService<NotificationManager>().notify(id, build())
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
