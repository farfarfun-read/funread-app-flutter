package com.farfarfun.funread.service

import android.content.Intent
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.DownloadFile
import com.farfarfun.funread.api.DownloadQueue
import com.farfarfun.funread.api.downloadFile
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.help.LifecycleHelp
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class DownloadService : BaseService() {
    private data class Command(val startId: Int, val request: DownloadFile? = null, val cancel: Long? = null)

    private val commands = Channel<Command>(Channel.UNLIMITED)
    private lateinit var consumer: Job
    private val notices by lazy { DownloadNotification(this) }
    private val queue by lazy { DownloadQueue(SystemDownloads(this)) }

    override fun onCreate() {
        super.onCreate()
        consumer = lifecycleScope.launch {
            var lastStart = 0
            var poll: Job? = null
            for (command in commands) {
                if (command.startId != 0) lastStart = command.startId
                poll?.cancel()
                val active = try {
                    update(command)
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    report(error)
                    false
                }
                if (active) {
                    poll = launch {
                        delay(1000)
                        commands.send(Command(0))
                    }
                } else {
                    stopSelfResult(lastStart)
                }
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        val command = when (intent?.action) {
            IntentAction.start -> {
                val file = downloadFile(intent.getStringExtra("url"), intent.getStringExtra("fileName"))
                if (file == null) toastOnUi(R.string.download_error)
                Command(startId, request = file)
            }
            IntentAction.stop -> Command(startId, cancel = intent.getLongExtra("downloadId", 0))
            else -> Command(startId)
        }
        commands.trySend(command)
        return START_STICKY
    }

    private suspend fun update(command: Command): Boolean {
        val result = withContext(IO) { queue.update(command.request, command.cancel) }
        if (result.duplicate) toastOnUi(R.string.already_in_download)
        else if (command.request != null && result.error == null) toastOnUi(R.string.download_start)
        result.error?.let { report(it) }
        for (event in result.events) {
            runCatching { notices.show(event) }.onFailure { AppLog.put("更新下载通知失败", it) }
            if (event.uri != null && event.id != command.cancel && LifecycleHelp.hasFocusedActivity()) {
                runCatching { notices.openIntent(event)?.let { startActivity(it) } }
                    .onFailure { AppLog.put("打开下载文件失败", it) }
            }
        }
        return result.active
    }

    private fun report(error: Exception) {
        toastOnUi(R.string.download_error)
        AppLog.put(getString(R.string.download_error), error)
    }

    override fun onDestroy() {
        consumer.cancel()
        commands.close()
        notices.clear()
        super.onDestroy()
    }

    override fun startForegroundNotification() {
        startDataSyncForeground(NotificationId.DownloadService, notices.summary())
    }
}
