package com.farfarfun.funread.api

internal enum class MangaLoad { Ignore, Previous, Current, Next, Failed, Empty, NoImages }

internal enum class MangaAuto { Off, Page, Scroll }

internal data class MangaMotion(val running: MangaAuto, val snapOption: Boolean, val snap: Boolean, val millis: Int)
