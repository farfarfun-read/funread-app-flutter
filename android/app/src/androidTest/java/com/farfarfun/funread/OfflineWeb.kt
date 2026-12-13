package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.web.HttpServer
import org.json.JSONObject
import org.junit.Assert.assertEquals
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest

internal fun offlineWeb(bookUrl: String, original: Boolean): String {
    val server = HttpServer(0)
    val report = StringBuilder()
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val config = """{"font":17,"theme":"雪😀","enabled":true}"""
    val origin = "http://localhost:1122"
    val headers = listOf(
        "Content-Type", "X-Content-Type-Options", "Access-Control-Allow-Origin", "Vary",
        "Access-Control-Allow-Methods", "Access-Control-Allow-Headers", "Access-Control-Max-Age"
    )
    fun request(
        path: String, code: Int = 200, method: String = "GET", data: String? = null,
        from: String = origin, record: Boolean = true
    ): String {
        val http = URL("http://127.0.0.1:${server.listeningPort}$path").openConnection() as HttpURLConnection
        try {
            http.connectTimeout = 5000
            http.readTimeout = 10000
            http.requestMethod = method
            http.instanceFollowRedirects = false
            http.setRequestProperty("Origin", from)
            if (data != null) {
                http.doOutput = true
                http.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                http.outputStream.use { it.write(data.toByteArray()) }
            }
            assertEquals("$method $path", code, http.responseCode)
            val stream = if (code >= 400) http.errorStream else http.inputStream
            val bytes = stream?.use { it.readBytes() } ?: byteArrayOf()
            if (record) {
                val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
                report.appendLine("$method $path $code ${headers.map(http::getHeaderField)} ${bytes.size} $hash")
            }
            return String(bytes, Charsets.UTF_8)
        } finally {
            http.disconnect()
        }
    }

    server.start()
    try {
        check(request("/").contains("<html", ignoreCase = true))
        request("/missing-fixture.txt", 404)
        assertEquals("Forbidden origin", request("/getReadConfig", 403, from = "https://remote.invalid"))
        request("/saveReadConfig", 204, method = "OPTIONS")
        val url = URLEncoder.encode(bookUrl, "UTF-8")
        check(!JSONObject(request("/getChapterList")).getBoolean("isSuccess"))
        check(!JSONObject(request("/getBookContent?url=$url&index=invalid")).getBoolean("isSuccess"))
        val chapters = JSONObject(request("/getChapterList?url=$url")).getJSONArray("data")
        assertEquals("Offline text", chapters.getJSONObject(0).getString("title"))
        val content = JSONObject(request("/getBookContent?url=$url&index=0")).getString("data")
        check("甲😀乙𠮷" in content)
        val previous = JSONObject(request("/getReadConfig", record = false))
        if (original) check(!previous.getBoolean("isSuccess"))
        else assertEquals(config, previous.getString("data"))
        check(JSONObject(request("/saveReadConfig", method = "POST", data = config)).getBoolean("isSuccess"))
        assertEquals(config, JSONObject(request("/getReadConfig")).getString("data"))
        report.append(offlineSockets())
        return report.toString()
    } finally {
        server.stop()
        WebService.stop(context)
    }
}
