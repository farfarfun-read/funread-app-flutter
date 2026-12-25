package com.farfarfun.funread.api

internal fun AutoPageState.next(event: AutoPageEvent) = when (event) {
    AutoPageEvent.START -> AutoPageState.ANIMATING
    AutoPageEvent.START_TIMER -> AutoPageState.TIMER
    AutoPageEvent.STOP -> AutoPageState.STOPPED
    AutoPageEvent.PAUSE -> when (this) {
        AutoPageState.ANIMATING -> AutoPageState.PAUSED
        AutoPageState.TIMER -> AutoPageState.TIMER_PAUSED
        else -> this
    }
    AutoPageEvent.RESUME -> when (this) {
        AutoPageState.PAUSED -> AutoPageState.ANIMATING
        AutoPageState.TIMER_PAUSED -> AutoPageState.TIMER
        else -> this
    }
}

internal fun autoPageStep(motion: DoubleArray, height: Int, seconds: Int, elapsed: Long, scroll: Boolean): Boolean {
    motion[0] += height / (seconds * 1000.0) * elapsed
    if (motion[0] < 1) return false
    val offset = motion[0].toInt()
    motion[0] -= offset
    motion[1] = offset.toDouble()
    if (scroll) return false
    motion[2] = (motion[2].toInt() + offset).toDouble()
    return motion[2] >= height
}

internal fun keepAwake(seconds: Int, systemMs: Int, autoPage: Boolean): Long {
    val requested = seconds * 1000L
    return when {
        autoPage || seconds < 0 -> -1L
        requested > systemMs -> requested
        else -> 0L
    }
}
