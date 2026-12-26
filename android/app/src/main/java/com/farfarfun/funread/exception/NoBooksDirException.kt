package com.farfarfun.funread.exception

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R

class NoBooksDirException: NoStackTraceException(appCtx.getString(R.string.no_books_dir))