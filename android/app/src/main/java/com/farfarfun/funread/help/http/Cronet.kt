package com.farfarfun.funread.help.http

import com.farfarfun.funread.lib.cronet.CronetInterceptor
import com.farfarfun.funread.help.config.AppConfig
import okhttp3.Interceptor

internal val cronetRoute = optionalTransport { if (AppConfig.isCronet) CronetInterceptor else null }

internal fun optionalTransport(current: () -> Interceptor?) = Interceptor { chain ->
    current()?.intercept(chain) ?: chain.proceed(chain.request())
}
