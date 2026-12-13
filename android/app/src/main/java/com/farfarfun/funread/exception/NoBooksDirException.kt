package com.farfarfun.funread.exception

import com.farfarfun.funread.R
import splitties.init.appCtx

class NoBooksDirException: NoStackTraceException(appCtx.getString(R.string.no_books_dir))