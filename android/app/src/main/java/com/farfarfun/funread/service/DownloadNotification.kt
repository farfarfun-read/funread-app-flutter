package com.farfarfun.funread.service

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.webkit.MimeTypeMap
import androidx.core.app.NotificationCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.api.DownloadEvent
import com.farfarfun.funread.api.DownloadPhase
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.utils.IntentType

internal class DownloadNotification(private val context: Context) {
    private val group = "${context.packageName}.download"
    private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val active = mutableMapOf<Long, DownloadEvent>()
    private val flags = PendingIntent.FLAG_UPDATE_CURRENT or
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)

    private fun builder() = NotificationCompat.Builder(context, AppConst.channelIdDownload)
        .setSmallIcon(R.drawable.ic_download)
        .setSubText(context.getString(R.string.action_download))
        .setOnlyAlertOnce(true)

    fun summary(): Notification = builder()
        .setGroup(group)
        .setGroupSummary(true)
        .setOngoing(true)
        .build()

    // Both the notification and the PendingIntent must distinguish the complete 64-bit ID.
    fun tag(id: Long) = "$group.$id"

    fun cancelIntent(id: Long) = Intent(context, DownloadService::class.java)
        .setAction(IntentAction.stop)
        .setData(Uri.fromParts("download", tag(id), null))
        .putExtra("downloadId", id)

    fun openIntent(event: DownloadEvent): Intent? {
        val uri = event.uri ?: return null
        val name = event.file?.name ?: return null
        val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.').lowercase())
            ?: IntentType.from(name)
        return Intent(Intent.ACTION_VIEW).setDataAndType(uri, type)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    fun build(event: DownloadEvent): Notification {
        val phase = event.state.phase
        val label = when (phase) {
            DownloadPhase.PENDING -> R.string.wait_download
            DownloadPhase.PAUSED -> R.string.pause
            DownloadPhase.RUNNING -> R.string.downloading
            DownloadPhase.SUCCESS -> R.string.download_success
            DownloadPhase.FAILED -> R.string.download_error
            DownloadPhase.CANCEL -> error("Cancelled downloads have no notification")
        }
        val notification = builder()
            .setContentTitle(checkNotNull(event.file).name)
            .setContentText(context.getString(label))
            .setOngoing(phase.active)
            .setAutoCancel(!phase.active)
        if (phase.active) {
            val percent = event.state.percent
            val cancel = PendingIntent.getService(context, 0, cancelIntent(event.id), flags)
            notification.setGroup(group)
                .setProgress(100, percent.coerceAtLeast(0), percent < 0)
                .addAction(R.drawable.ic_stop_black_24dp, context.getString(R.string.cancel), cancel)
        } else {
            // Keep completed files openable after the foreground group and service are gone.
            openIntent(event)?.let { intent ->
                notification.setContentIntent(PendingIntent.getActivity(context, 0, intent, flags))
            }
        }
        return notification.build()
    }

    fun show(event: DownloadEvent) {
        if (event.state.phase.active) {
            if (active[event.id] == event) return
        } else {
            active.remove(event.id)
        }
        val tag = tag(event.id)
        if (event.state.phase == DownloadPhase.CANCEL) {
            manager.cancel(tag, NotificationId.Download)
        } else {
            manager.notify(tag, NotificationId.Download, build(event))
            if (event.state.phase.active) active[event.id] = event
        }
    }

    fun clear() {
        active.keys.forEach { manager.cancel(tag(it), NotificationId.Download) }
        active.clear()
    }
}
