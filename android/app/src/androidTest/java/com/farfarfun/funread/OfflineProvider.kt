package com.farfarfun.funread

import android.content.ContentValues
import android.database.Cursor
import android.graphics.Bitmap
import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.TextFile
import com.farfarfun.funread.utils.GSON
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import java.io.File

internal fun offlineProvider(readerUrl: String): String = buildString {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val resolver = context.contentResolver
    val authority = "${context.packageName}.readerProvider"
    val provider = checkNotNull(context.packageManager.resolveContentProvider(authority, 0))
    check(provider.enabled && !provider.exported)
    fun uri(path: String) = Uri.parse("content://$authority/$path")
    fun insert(path: String, body: String) {
        assertNull(resolver.insert(uri("$path/insert"), ContentValues().apply { put("json", body) }))
    }
    fun query(path: String, url: String? = null, index: String? = null, success: Boolean = true,
              cover: String? = null): JSONObject {
        val address = uri("$path/query").buildUpon()
        if (url != null) address.appendQueryParameter("url", url)
        if (index != null) address.appendQueryParameter("index", index)
        if (cover != null) address.appendQueryParameter("path", cover)
        val cursor = checkNotNull(resolver.query(address.build(), null, null, null, null))
        return cursor.use {
            assertEquals(listOf("result"), it.columnNames.toList())
            assertEquals(1, it.count)
            check(it.moveToFirst())
            assertEquals(Cursor.FIELD_TYPE_STRING, it.getType(0))
            val result = JSONObject(it.getString(0))
            assertEquals("$path $url $index", success, result.getBoolean("isSuccess"))
            if (!success) check(result.getString("errorMsg").isNotEmpty())
            if (path == "book/cover") {
                // The platform's Bitmap JSON can contain process-specific native handles.
                val data = result.getJSONObject("data")
                val fields = data.keys().asSequence().sorted().toList()
                val size = listOf("mWidth" to 84, "mHeight" to 112).map { (field, expected) ->
                    if (data.has(field)) data.getInt(field).also { assertEquals(expected, it) } else null
                }
                assertEquals("", result.getString("errorMsg"))
                appendLine("$path $fields $size")
            } else if (path !in listOf("books", "bookSources", "rssSources")) appendLine("$path $result")
            result
        }
    }
    fun entries(path: String, key: String, prefix: String): List<JSONObject> {
        val data = query(path).getJSONArray("data")
        return (0 until data.length()).map { data.getJSONObject(it) }
            .filter { it.getString(key).startsWith(prefix) }.also { appendLine("$path $it") }
    }
    assertNull(resolver.query(uri("missing/query"), null, null, null, null))
    assertEquals(-1, resolver.delete(uri("missing/delete"), null, null))
    for (kind in listOf("bookSource", "rssSource")) {
        val field = if (kind == "bookSource") "bookSource" else "source"
        val key = "${field}Url"
        val name = "${field}Name"
        val prefix = "https://provider.invalid/$kind/"
        fun source(id: Int, title: String) = JSONObject().put(key, "$prefix$id?x=雪 +&😀")
            .put(name, title).put("customOrder", -id)
        val first = source(1, "标题一")
        val second = source(2, "标题二")
        val invalid = source(3, "")
        val batch = "[$first,$second,$invalid]"
        query(kind, success = false)
        query(kind, "", success = false)
        insert(kind, "{")
        insert(kind, invalid.toString())
        query(kind, invalid.getString(key), success = false)
        insert(kind, first.toString())
        assertEquals("标题一", query(kind, first.getString(key)).getJSONObject("data").getString(name))
        first.put(name, "新版")
        insert("${kind}s", "[$first,$second,$invalid]")
        assertEquals("新版", query(kind, first.getString(key)).getJSONObject("data").getString(name))
        assertEquals(listOf("标题二", "新版"), entries("${kind}s", key, prefix).map { it.getString(name) })
        assertEquals(0, resolver.delete(uri("${kind}s/delete"), "[]", null))
        assertEquals(2, entries("${kind}s", key, prefix).size)
        assertEquals(0, resolver.delete(uri("${kind}s/delete"), batch, null))
        for (item in listOf(first, second)) query(kind, item.getString(key), success = false)
    }
    val prefix = "https://provider.invalid/book/"
    val books = listOf("雪", "云", "月").mapIndexed { i, name ->
        Book(bookUrl = "$prefix$i", name = name, author = "Provider", origin = "https://provider.invalid",
            durChapterTime = i.toLong(), latestChapterTime = 20L - i, lastCheckTime = 0L, order = i % 2)
    }
    val mode = AppConfig.bookshelfSort
    try {
        insert("book", "{")
        books.forEach { insert("book", GSON.toJson(it)) }
        insert("book", GSON.toJson(books.first().copy(durChapterPos = 205)))
        assertEquals(205, appDb.bookDao.getBook(books.first().bookUrl)?.durChapterPos)
        for (sort in -1..5) {
            AppConfig.bookshelfSort = sort
            val names = entries("books", "bookUrl", prefix).map { it.getString("name") }
            assertEquals(3, names.size)
            if (sort !in 1..3) assertEquals(listOf("月", "云", "雪"), names)
        }
        for (path in listOf("book/refreshToc", "book/chapter", "book/content")) {
            query(path, success = false)
        }
        query("book/refreshToc", books.first().bookUrl, success = false)
        val cover = File(context.cacheDir, "provider 雪 &+.png")
        val image = Bitmap.createBitmap(84, 112, Bitmap.Config.ARGB_8888)
        try {
            image.eraseColor(0xff336699.toInt())
            cover.outputStream().use { check(image.compress(Bitmap.CompressFormat.PNG, 100, it)) }
            query("book/cover", cover = cover.canonicalPath)
            query("book/cover")
        } finally {
            image.recycle()
            cover.delete()
        }
        val file = File(context.filesDir, "provider test.txt")
        file.writeText("\uFEFF第一章 起\n" + "雪😀\n".repeat(500) + "第二章 终\n" + "山\n".repeat(500))
        val local = Book(bookUrl = file.absolutePath, type = BookType.local or BookType.text,
            originName = file.name, charset = "UTF-8", latestChapterTime = file.lastModified(),
            tocUrl = "^第[一二]章 [起终]")
        try {
            TextFile.clear()
            appDb.bookDao.insert(local)
            val toc = query("book/refreshToc", local.bookUrl).getJSONArray("data")
            assertEquals(2, toc.length())
            assertEquals(toc.toString(), query("book/chapter", local.bookUrl).getJSONArray("data").toString())
            check("雪😀" in query("book/content", local.bookUrl, "0").getString("data"))
        } finally {
            appDb.bookDao.delete(local)
            TextFile.clear()
            file.delete()
        }
        val chapter = query("book/chapter", readerUrl).getJSONArray("data").getJSONObject(0)
        assertEquals("Offline text", chapter.getString("title"))
        query("book/content", readerUrl, "invalid", false)
        check("甲😀乙𠮷" in query("book/content", readerUrl, "0").getString("data"))
    } finally {
        AppConfig.bookshelfSort = mode
        appDb.bookDao.delete(*books.toTypedArray())
    }
}
