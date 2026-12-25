package com.farfarfun.funread.lib.mobi

import java.nio.ByteBuffer

internal fun MobiReader.readMobiEntryHeaders(buffer: ByteBuffer) = readOriginalHeaders(buffer)
