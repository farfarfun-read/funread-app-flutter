package com.farfarfun.funread.api

import android.app.DownloadManager
import java.math.BigInteger

internal fun validDownloadName(value: String): Boolean {
    val encoded = value.toByteArray()
    return value.isNotEmpty() && encoded.size <= 255 && encoded.toString(Charsets.UTF_8) == value &&
        value == value.trim() && !value.endsWith('.') && value.none {
            it.isISOControl() || it in "\\/:*?\"<>|" || it in '\u202a'..'\u202e' || it in '\u2066'..'\u2069'
        }
}

internal fun DownloadRow.state(cancel: Boolean): DownloadState {
    val phase = when (status) {
        DownloadManager.STATUS_PENDING -> DownloadPhase.PENDING
        DownloadManager.STATUS_RUNNING -> DownloadPhase.RUNNING
        DownloadManager.STATUS_PAUSED -> DownloadPhase.PAUSED
        DownloadManager.STATUS_SUCCESSFUL -> DownloadPhase.SUCCESS
        else -> DownloadPhase.FAILED
    }
    if (!phase.active) return DownloadState(phase)
    if (cancel) return DownloadState(DownloadPhase.CANCEL)
    val percent = if (total <= 0) -1 else {
        val bytes = BigInteger.valueOf(received.coerceIn(0L, total))
        (bytes * BigInteger.valueOf(100) / BigInteger.valueOf(total)).toInt()
    }
    return DownloadState(phase, percent)
}
