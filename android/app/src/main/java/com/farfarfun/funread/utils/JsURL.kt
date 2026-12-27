package com.farfarfun.funread.utils

import androidx.annotation.Keep
import java.net.URL

@Keep
@Suppress("MemberVisibilityCanBePrivate")
class JsURL(url: String, baseUrl: String? = null) {

    val searchParams: Map<String, String>?
    val host: String
    val origin: String
    val pathname: String

    init {
        val mUrl = URL(baseUrl?.takeIf { it.isNotEmpty() }?.let(::URL), url)
        host = mUrl.host
        origin = if (mUrl.port > 0) {
            "${mUrl.protocol}://$host:${mUrl.port}"
        } else {
            "${mUrl.protocol}://$host"
        }
        pathname = mUrl.path
        searchParams = mUrl.query?.let { query ->
            val map = hashMapOf<String, String>()
            val fields = queryFields(query)
            for (i in fields.indices step 2) map[fields[i]] = fields[i + 1]
            map
        }
    }
}
