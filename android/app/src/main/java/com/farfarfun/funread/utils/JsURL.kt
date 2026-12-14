package com.farfarfun.funread.utils

import androidx.annotation.Keep
import com.farfarfun.funread.model.NativeCore
import java.net.URL
import java.net.URLDecoder

@Keep
@Suppress("MemberVisibilityCanBePrivate")
class JsURL(url: String, baseUrl: String? = null) {

    val searchParams: Map<String, String>?
    val host: String
    val origin: String
    val pathname: String

    init {
        val mUrl = if (!baseUrl.isNullOrEmpty()) {
            val base = URL(baseUrl)
            URL(base, url)
        } else {
            URL(url)
        }
        host = mUrl.host
        origin = if (mUrl.port > 0) {
            "${mUrl.protocol}://$host:${mUrl.port}"
        } else {
            "${mUrl.protocol}://$host"
        }
        pathname = mUrl.path
        searchParams = mUrl.query?.let { query ->
            val map = hashMapOf<String, String>()
            val fields = if (NativeCore.available) NativeCore.queryFields(query.toCharArray()) else null
            if (fields != null) {
                for (i in fields.indices step 2) map[fields[i]] = fields[i + 1]
            } else {
                for (part in query.split('&')) {
                    val i = part.indexOf('=')
                    if (i >= 0) map[part.substring(0, i)] = URLDecoder.decode(part.substring(i + 1), "utf-8")
                }
            }
            map
        }
    }


}
