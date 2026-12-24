package com.farfarfun.funread.api

// Shared with rust/src/api/auto_page.rs.
internal enum class AutoPageState { STOPPED, ANIMATING, PAUSED, TIMER, TIMER_PAUSED }
internal enum class AutoPageEvent { START, START_TIMER, PAUSE, RESUME, STOP }
