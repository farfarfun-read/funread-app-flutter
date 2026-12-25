package com.farfarfun.funread.help.http

import com.farfarfun.funread.lib.cronet.CronetInterceptor
import com.farfarfun.funread.lib.cronet.CronetLoader
import com.farfarfun.funread.help.config.AppConfig
import okhttp3.Interceptor

object Cronet {

    val loader: LoaderInterface? by lazy {
        CronetLoader
    }

    fun preDownload() {
        loader?.preDownload()
    }

    internal val route = optionalTransport { if (AppConfig.isCronet) interceptor else null }

    val interceptor: Interceptor? by lazy {
        CronetInterceptor(cookieJar)
    }

    interface LoaderInterface {

        fun install(): Boolean

        fun preDownload()

    }

}

internal fun optionalTransport(current: () -> Interceptor?) = Interceptor { chain ->
    current()?.intercept(chain) ?: chain.proceed(chain.request())
}
