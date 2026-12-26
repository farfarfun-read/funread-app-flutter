package com.farfarfun.funread.service

import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.playbackMinutes
import com.farfarfun.funread.api.timerMinutes
import com.farfarfun.funread.utils.postEvent
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

internal class PlaybackTimer(
    private val service: LifecycleService,
    private val event: String,
    private val paused: () -> Boolean,
    private val update: (Int) -> Unit,
    private val notifyPlayer: () -> Unit,
    private val stop: () -> Unit
) {
    private var job: Job? = null

    fun add(minutes: Int) = set(timerMinutes(minutes, add = true, paused = paused()))

    @Synchronized
    fun set(minutes: Int) {
        job?.cancel()
        val initial = playbackMinutes(minutes)
        update(initial)
        postEvent(event, initial)
        notifyPlayer()
        if (initial == 0) {
            job = null
            return
        }
        job = service.lifecycleScope.launch {
            var left = initial
            while (isActive) {
                delay(60_000)
                val next = timerMinutes(left, add = false, paused = paused())
                if (next == left) continue
                update(next)
                val expired = left > 0 && next == 0
                if (expired) stop()
                postEvent(event, next)
                if (expired) break
                notifyPlayer()
                left = next
            }
        }
    }
}
