package com.farfarfun.funread.api

// Ordinals are shared with rust/src/api/progress.rs.
internal enum class ProgressMode { SYNC, OPEN, BATCH }
internal enum class ProgressAction { IGNORE, UPLOAD, EQUAL, NOTIFY, PROMPT, APPLY }
internal enum class ReaderDirectory { CACHED, RELOAD, MISSING_SOURCE }
internal enum class PrefetchAction { SKIP, REFRESH, DOWNLOAD }
