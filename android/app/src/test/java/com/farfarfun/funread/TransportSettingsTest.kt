package com.farfarfun.funread

import com.farfarfun.funread.help.http.optionalTransport
import com.farfarfun.funread.lib.cronet.matchesCronetDigest
import com.farfarfun.funread.lib.cronet.redirectRequest
import com.farfarfun.funread.lib.cronet.uploadProvider
import com.farfarfun.funread.model.NativeCore
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import okhttp3.RequestBody.Companion.toRequestBody
import org.chromium.net.UploadDataSink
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
    fun onlyVerifiedLibrariesAndMatchingVersionsAreAccepted() {
        val file = File.createTempFile("cronet-test", ".part")
        try {
            val hash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
            file.writeText("abc")
            check(matchesCronetDigest(file, hash))
            file.appendText("d")
            check(!matchesCronetDigest(file, hash))
            check(NativeCore.cronetLibrary("wrong") == null)
            val (abi, url, digest) = checkNotNull(NativeCore.cronetLibrary(BuildConfig.Cronet_Version))
            check(url.contains("/$abi/") && digest.length == 64)
        } finally {
            file.delete()
        }
    }

    @Test
    fun redirectsPreserveBodiesButDoNotForwardOtherOriginsCredentials() {
        val request = Request.Builder().url("https://one.invalid/start").post("payload".toRequestBody())
            .header("Authorization", "private").header("Cookie", "a=1").header("Content-Length", "7").build()
        val policy = checkNotNull(NativeCore.cronetResponse("h3", "br", "200", 302, request.method))
        check(policy.contentEquals(longArrayOf(4, -1, 1, 1)))
        val next = redirectRequest(request, "https://two.invalid/", policy.last() != 0L)
        check(next.method == "GET" && next.body == null && next.headers.size == 0)
        val same = redirectRequest(request, "https://one.invalid/next", false)
        check(same.body === request.body && same.headers == request.headers)
        check(NativeCore.cronetResponse("h2", "", "7", 204, "GET") == null)
    }

    @Test(timeout = 10000)
    fun uploadsRewindAfterPartialReadsAndRejectTruncation() {
        val executor = Executors.newCachedThreadPool()
        val sink = object : UploadDataSink() {
            override fun onReadSucceeded(finalChunk: Boolean) = Unit
            override fun onReadError(exception: Exception) = throw exception
            override fun onRewindSucceeded() = Unit
            override fun onRewindError(exception: Exception) = throw exception
        }
        try {
            for (size in listOf(24, 100000)) {
                val bytes = ByteArray(size) { it.toByte() }
                uploadProvider(bytes.toRequestBody(), executor).use { upload ->
                    upload.read(sink, ByteBuffer.allocate(4))
                    upload.rewind(sink)
                    val data = ByteBuffer.allocate(bytes.size)
                    while (data.hasRemaining()) upload.read(sink, data)
                    check(data.array().contentEquals(bytes))
                }
            }
            val invalid = object : okhttp3.RequestBody() {
                override fun contentType() = null
                override fun contentLength() = 90000L
                override fun writeTo(sink: okio.BufferedSink) = Unit
            }
            val broken = uploadProvider(invalid, executor)
            try {
                check(runCatching { broken.read(sink, ByteBuffer.allocate(4)) }.isFailure)
            } finally {
                broken.close()
            }
        } finally {
            executor.shutdownNow()
        }
    }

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
