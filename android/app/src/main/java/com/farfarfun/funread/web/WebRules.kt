package com.farfarfun.funread.web

import com.farfarfun.funread.model.NativeCore

internal fun webEndpoint(method: String, path: String) =
    NativeCore.webEndpoint(method.toByteArray(), path.toByteArray())

internal fun webServiceCommand(action: String?, running: Boolean) =
    NativeCore.webServiceCommand(action.orEmpty().toByteArray(), running)

internal fun webDebugFrame(state: Int) = NativeCore.webDebugFrame(state)

internal fun socketFields(payload: String) = NativeCore.socketFields(payload.toByteArray())
