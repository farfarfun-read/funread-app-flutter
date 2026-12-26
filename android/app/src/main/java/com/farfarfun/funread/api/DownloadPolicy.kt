package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun validDownloadName(value: String) = NativeCore.downloadName(value.toCharArray())

internal fun DownloadRow.state(cancel: Boolean): DownloadState {
    val state = checkNotNull(NativeCore.downloadState(status, received, total, cancel))
    return DownloadState(DownloadPhase.entries[state[0]], state[1])
}
