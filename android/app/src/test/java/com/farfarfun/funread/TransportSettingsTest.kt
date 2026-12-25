package com.farfarfun.funread

import com.farfarfun.funread.help.http.optionalTransport
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Test

class TransportSettingsTest {
    @Test
    fun existingClientsFollowChangesWithoutReplacingTheProxyTransport() {
        fun reply(name: String) = Interceptor { chain ->
            Response.Builder().request(chain.request()).code(200).message(name)
                .protocol(Protocol.HTTP_1_1).body("".toResponseBody()).build()
        }
        var selected: Interceptor? = null
        val route = optionalTransport { selected }
        val client = OkHttpClient.Builder().addInterceptor(route).addInterceptor(reply("default")).build()
        val proxy = client.newBuilder().apply { interceptors().remove(route) }.build()
        val request = Request.Builder().url("https://example.invalid/").build()
        fun result(using: OkHttpClient) = using.newCall(request).execute().use { it.message }
        assertEquals("default", result(client))
        selected = reply("enabled")
        assertEquals("enabled", result(client))
        assertEquals("default", result(proxy))
        selected = null
        assertEquals("default", result(client))
    }
}
