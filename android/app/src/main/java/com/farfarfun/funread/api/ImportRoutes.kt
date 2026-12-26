package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun importRoute(path: String?, host: String?) =
    checkNotNull(NativeCore.importRoute(path.orEmpty(), host.orEmpty()))

internal fun importKind(keys: Set<String>) = checkNotNull(NativeCore.importKind(keys.toTypedArray()))
