package com.farfarfun.funread

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.web.HttpServer
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import java.io.File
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
            if (path.startsWith("/cover?") && code == 200) {
                assertEquals("image/png", http.contentType)
                val cover = checkNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size))
                assertEquals(84, cover.width)
                assertEquals(112, cover.height)
                assertEquals(0xff336699.toInt(), cover.getPixel(42, 56))
                cover.recycle()
            }
            if (record) {
                val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
                report.appendLine("$method $path $code ${headers.map(http::getHeaderField)} ${bytes.size} $hash")
            }
            return String(bytes, Charsets.UTF_8)
        } finally {
            http.disconnect()
        }
    }

    fun api(path: String, body: String? = null, success: Boolean = true, record: Boolean = true): JSONObject {
        val method = if (body == null) "GET" else "POST"
        val result = JSONObject(request(path, method = method, data = body, record = record))
        assertEquals(path, success, result.getBoolean("isSuccess"))
        assertEquals(path, success, result.getString("errorMsg").isEmpty())
        return result
    }

    fun rows(path: String, key: String, prefix: String): List<JSONObject> {
        val result = api(path, record = false)
        val data = result.optJSONArray("data") ?: JSONArray(result.getString("data"))
        return (0 until data.length()).map(data::getJSONObject)
            .filter { it.getString(key).startsWith(prefix) }.also { report.appendLine("$path $it") }
    }

    fun sourceRoutes(kind: String, field: String) {
        val prefix = "https://web.invalid/$kind/"
        val urlKey = "${field}Url"
        val nameKey = "${field}Name"
        fun source(id: Int, name: String) = JSONObject().put(nameKey, name)
            .put(urlKey, "$prefix$id?x=雪+&😀").put("customOrder", -id)
        val first = source(1, "雪😀")
        val second = source(2, "山")
        val empty = source(3, "")
        val single = "/get$kind?url=" + URLEncoder.encode(first.getString(urlKey), "UTF-8")
        api("/get$kind", success = false)
        api(single, success = false)
        api("/save$kind", empty.toString(), false)
        api("/save$kind", first.toString())
        assertEquals("雪😀", api(single).getJSONObject("data").getString(nameKey))
        first.put(nameKey, "新")
        val batch = "[$first,$second,$empty]"
        api("/save${kind}s", "[]", false)
        assertEquals(2, api("/save${kind}s", batch).getJSONArray("data").length())
        assertEquals("新", api(single).getJSONObject("data").getString(nameKey))
        val selected = rows("/get${kind}s", urlKey, prefix)
        assertEquals(listOf("山", "新"), selected.map { it.getString(nameKey) })
        api("/delete${kind}s", "[]")
        assertEquals(2, rows("/get${kind}s", urlKey, prefix).size)
        api("/delete${kind}s", batch)
        api(single, success = false)
        api("/get$kind?url=" + URLEncoder.encode(second.getString(urlKey), "UTF-8"), success = false)
    }

    fun bookRoutes() {
        val book = Book(bookUrl = "https://web.invalid/fixture", origin = "https://web.invalid",
            name = "HTTP 雪", author = "作者", durChapterTime = 1L, latestChapterTime = 2L, lastCheckTime = 3L)
        val json = GSON.toJson(book)
        for (path in listOf("/saveBook", "/saveBookProgress", "/deleteBook")) api(path, "{", false)
        api("/saveBookProgress", GSON.toJson(BookProgress(book)), false)
        api("/saveBook", json)
        val progress = BookProgress(book).copy(durChapterIndex = 7, durChapterPos = 205,
            durChapterTitle = "第八章😀", durChapterTime = 4294967298L)
        api("/saveBookProgress", GSON.toJson(progress))
        assertEquals(progress, BookProgress(checkNotNull(appDb.bookDao.getBook(book.bookUrl))))
        assertEquals(205, rows("/getBookshelf", "bookUrl", book.bookUrl).single().getInt("durChapterPos"))
        api("/deleteBook", json)
        check(!appDb.bookDao.has(book.bookUrl))
        api("/addLocalBook", "{}", false)
        api("/refreshToc", success = false)
        api("/image", success = false)
        val file = File(context.cacheDir, "cover fixture.png")
        val bitmap = Bitmap.createBitmap(84, 112, Bitmap.Config.ARGB_8888)
        try {
            bitmap.eraseColor(0xff336699.toInt())
            file.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
            request("/cover?path=" + URLEncoder.encode(file.canonicalPath, "UTF-8"))
        } finally {
            bitmap.recycle()
            file.delete()
        }
    }

    fun replaceRoutes() {
        val rule = JSONObject().put("id", 1700000050000L).put("order", 7).put("name", "HTTP-test")
            .put("pattern", "雪").put("replacement", "山😀").put("isRegex", false)
        for (path in listOf("/saveReplaceRule", "/deleteReplaceRule", "/testReplaceRule")) {
            api(path, "{", false)
        }
        api("/saveReplaceRule", rule.toString())
        assertEquals(1, rows("/getReplaceRules", "name", "HTTP-test").size)
        val sample = JSONObject().put("rule", rule).put("text", "雪雪")
        assertEquals("山😀山😀", api("/testReplaceRule", sample.toString()).getString("data"))
        rule.put("pattern", "雪+").put("isRegex", true)
        sample.put("rule", rule.toString())
        assertEquals("山😀", api("/testReplaceRule", sample.toString()).getString("data"))
        api("/deleteReplaceRule", rule.toString())
        check(rows("/getReplaceRules", "name", "HTTP-test").isEmpty())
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
        sourceRoutes("BookSource", "bookSource")
        sourceRoutes("RssSource", "source")
        bookRoutes()
        replaceRoutes()
        report.append(offlineSockets())
        return report.toString()
    } finally {
        server.stop()
        WebService.stop(context)
    }
}
