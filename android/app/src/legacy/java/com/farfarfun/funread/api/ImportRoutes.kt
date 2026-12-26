package com.farfarfun.funread.api

import com.farfarfun.funread.ui.association.legacyImportKind
import com.farfarfun.funread.ui.association.legacyImportRoute

internal fun importRoute(path: String?, host: String?) = legacyImportRoute(path, host)
internal fun importKind(keys: Set<String>) = legacyImportKind(keys)
