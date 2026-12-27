package com.farfarfun.funread

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.TextFile
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.utils.GSON
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest

internal fun offlineBrowser() {
    val server = FixtureListener(sockets = false)
    val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
    server.start()
    try {
        fun checkAsset(path: String, file: String, mime: String, gzip: Boolean = false) {
            val http = URL("http://127.0.0.1:${server.listeningPort}$path").openConnection() as HttpURLConnection
            try {
                http.connectTimeout = 5000
                http.readTimeout = 15000
                http.setRequestProperty("Accept-Encoding", if (gzip) "gzip" else "identity")
                assertEquals(path, 200, http.responseCode)
                assertEquals(path, mime, http.contentType.substringBefore(';'))
                assertEquals(path, "nosniff", http.getHeaderField("X-Content-Type-Options"))
                check(http.contentLength >= 0) { "Missing asset length for $path" }
                fun digest(input: java.io.InputStream) = input.use {
                    val hash = MessageDigest.getInstance("SHA-256")
                    val bytes = ByteArray(32768)
                    var size = 0
                    while (true) {
                        val read = it.read(bytes)
                        if (read < 0) break
                        hash.update(bytes, 0, read)
                        size += read
                    }
                    size to hash.digest()
                }
                val (expectedSize, expected) = digest(assets.open("web/flutter/$file"))
                val body = if (gzip) {
                    assertEquals("gzip", http.contentEncoding)
                    assertEquals("Accept-Encoding", http.getHeaderField("Vary"))
                    check(http.contentLength in 1 until expectedSize)
                    java.util.zip.GZIPInputStream(http.inputStream)
                } else {
                    assertEquals(path, expectedSize, http.contentLength)
                    http.inputStream
                }
                val (size, actual) = digest(body)
                assertEquals(path, expectedSize, size)
                check(expected.contentEquals(actual)) { path }
            } finally {
                http.disconnect()
            }
        }
        for ((file, mime) in mapOf(
            "index.html" to "text/html", "main.dart.js" to "text/javascript",
            "canvaskit/canvaskit.wasm" to "application/wasm", "assets/fonts/NotoSansCJKsc-Regular.otf" to "font/otf",
            "assets/schemas/book.json" to "application/json", "assets/schemas/rss.json" to "application/json",
            "flutter_bootstrap.js" to "text/javascript", "help/appHelp.html" to "text/html"
        )) {
            val path = if (file == "index.html") "" else file
            checkAsset("/flutter/$path", file, mime)
        }
        checkAsset("/flutter/main.dart.js", "main.dart.js", "text/javascript", gzip = true)
        for (path in listOf("/", "/index.html", "/vue", "/vue/", "/vue/index.html", "/flutter",
            "/uploadBook", "/uploadBook/", "/uploadBook/index.html")) {
            checkAsset(path, "index.html", "text/html")
        }
        for (path in listOf("/favicon.ico", "/vue/favicon.ico", "/flutter/favicon.ico")) {
            checkAsset(path, "favicon.ico", "image/x-icon")
        }
        for (path in listOf("/help", "/help/", "/help/index.html")) {
            checkAsset(path, "help/entry.html", "text/html")
        }
    } finally {
        server.stop()
    }
}

internal fun offlineWeb(bookUrl: String, original: Boolean): String {
    val server = FixtureListener(sockets = false)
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
        from: String = origin, record: Boolean = true, contentType: String = "application/json; charset=utf-8"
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
                http.setRequestProperty("Content-Type", contentType)
                http.outputStream.use { it.write(data.toByteArray()) }
            }
            assertEquals("$method $path", code, http.responseCode)
            val stream = if (code >= 400) http.errorStream else http.inputStream
            val bytes = stream?.use { it.readBytes() } ?: byteArrayOf()
            if ((path.startsWith("/cover?") || path.startsWith("/image?")) && code == 200) {
                assertEquals("image/png", http.contentType)
                val cover = checkNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size))
                assertEquals(84, cover.width)
                assertEquals(112, cover.height)
                assertEquals(0xff336699.toInt(), cover.getPixel(42, 56))
                cover.recycle()
            }
            if (record) {
                val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
                val metadata = "$method $path $code ${headers.map(http::getHeaderField)}"
                if (path == "/") {
                    // Each release has a different shell. Compare the complete response to that APK's entry.
                    val phase = InstrumentationRegistry.getArguments().getString("phase")
                    val entry = if (phase == "upgrade") "web/flutter/index.html" else "web/index.html"
                    check(context.assets.open(entry).use { it.readBytes() }.contentEquals(bytes)) { entry }
                    android.util.Log.i("OfflineWeb", "$phase $metadata $entry ${bytes.size} $hash")
                    report.appendLine(metadata)
                } else {
                    report.appendLine("$metadata ${bytes.size} $hash")
                }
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

    fun uploadBook() {
        val folder = File(context.filesDir, "web-fixture").apply { mkdirs() }
        val file = File(folder, "fixture-web.txt")
        val oldFolder = AppConfig.defaultBookTreeUri
        check(!file.exists() && appDb.bookDao.getBookByFileName(file.name) == null)
        val boundary = "FunreadBoundary131"
        val line = "雪乡原野𠮷😀abc123\r\n"
        val text = "\uFEFF第一章 起\n" + line.repeat(200) + "第二章 终\n" + line.repeat(150)
        val body = "--$boundary\r\nContent-Disposition: form-data; name=\"fileName\"\r\n\r\n${file.name}\r\n" +
            "--$boundary\r\nContent-Disposition: form-data; name=\"fileData\"; filename=\"${file.name}\"\r\n" +
            "Content-Type: text/plain\r\n\r\n$text\r\n--$boundary--\r\n"
        try {
            AppConfig.defaultBookTreeUri = Uri.fromFile(folder).toString()
            val response = JSONObject(request("/addLocalBook", method = "POST", data = body,
                contentType = "multipart/form-data; boundary=$boundary"))
            check(response.getBoolean("isSuccess") && response.getBoolean("data")) { response.toString() }
            assertEquals(text, file.readText())
            val book = checkNotNull(appDb.bookDao.getBookByFileName(file.name))
            book.charset = "UTF-8"
            book.tocUrl = "^第[一二]章 [起终]"
            appDb.bookDao.update(book)
            TextFile.clear()
            val url = URLEncoder.encode(book.bookUrl, "UTF-8")
            val toc = api("/refreshToc?url=$url").getJSONArray("data")
            assertEquals(2, toc.length())
            assertEquals(toc.toString(), api("/getChapterList?url=$url").getJSONArray("data").toString())
            check("雪乡原野𠮷😀" in api("/getBookContent?url=$url&index=1").getString("data"))
        } finally {
            AppConfig.defaultBookTreeUri = oldFolder
            TextFile.clear()
            appDb.bookDao.getBookByFileName(file.name)?.let { appDb.bookDao.delete(it) }
            file.delete()
            folder.delete()
        }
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
        // A web client can explicitly rewind and clear a stale title without a local TOC.
        val edited = checkNotNull(appDb.bookDao.getBook(book.bookUrl)).copy(
            group = 256, customCoverUrl = "offline-cover", lastCheckCount = 8, variable = """{"custom":"keep"}"""
        )
        appDb.bookDao.update(edited)
        val rewind = progress.copy(durChapterIndex = 1, durChapterPos = 0, durChapterTitle = null, durChapterTime = 2L)
        api("/saveBookProgress", GSON.toJson(rewind), record = false)
        val stored = checkNotNull(appDb.bookDao.getBook(book.bookUrl))
        assertEquals(rewind, BookProgress(stored))
        check(stored.group == 256L && stored.customCoverUrl == edited.customCoverUrl &&
            stored.variable == edited.variable && stored.lastCheckCount == 8)
        api("/deleteBook", json)
        check(!appDb.bookDao.has(book.bookUrl))
        api("/addLocalBook", "{}", false)
        api("/refreshToc", success = false)
        api("/image", success = false)
        val file = File(context.cacheDir, "cover fixture.png")
        val src = "https://offline.invalid/雪+&.png"
        val image = BookHelp.getImage(checkNotNull(appDb.bookDao.getBook(bookUrl)), src)
        val bitmap = Bitmap.createBitmap(84, 112, Bitmap.Config.ARGB_8888)
        try {
            bitmap.eraseColor(0xff336699.toInt())
            file.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
            request("/cover?path=" + URLEncoder.encode(file.canonicalPath, "UTF-8"))
            file.copyTo(image, overwrite = true)
            request("/image?url=" + URLEncoder.encode(bookUrl, "UTF-8") +
                "&path=" + URLEncoder.encode(src, "UTF-8") + "&width=84")
        } finally {
            bitmap.recycle()
            file.delete()
            image.delete()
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
        uploadBook()
        return report.toString()
    } finally {
        server.stop()
        WebService.stop(context)
    }
}
