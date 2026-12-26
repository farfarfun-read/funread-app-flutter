package com.farfarfun.funread

import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.lib.webdav.WebDavException
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.defaultSharedPreferences
import fi.iki.elonen.NanoHTTPD
import fi.iki.elonen.NanoHTTPD.Response.Status
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.DataInputStream
import java.io.File
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class ProgressWriteTest {
    @Test
    fun writeToLoopback() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("dav") == "loopback")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName == "com.farfarfun.funread.debug")
        val end = SystemClock.elapsedRealtime() + 30000
        while (!NetworkUtils.isAvailable() && SystemClock.elapsedRealtime() < end) SystemClock.sleep(200)
        check(NetworkUtils.isAvailable()) { "No active emulator network for WebDAV upload" }
        File(context.filesDir, "dav-upload.txt").writeText(offlineWebDav(upload = true))
    }
}

internal fun offlineWebDav(upload: Boolean = false, checkFailures: Boolean = false): String = runBlocking(Dispatchers.IO) {
    val credentials = Authorization("ci", "synthetic")
    val requests = ConcurrentLinkedQueue<String>()
    val writes = ConcurrentLinkedQueue<String>()
    val payload = byteArrayOf(0, 13, 10, -1, -128, 42)
    val directory = """<d:response><d:href>/books/</d:href><d:propstat><d:prop>
        <d:getcontenttype>httpd/unix-directory</d:getcontenttype>
        </d:prop></d:propstat></d:response>"""
    val children = """<d:response><d:href>/books/sub</d:href><d:propstat><d:prop>
        <d:resourcetype><d:collection/></d:resourcetype>
        <d:getcontentlength>invalid</d:getcontentlength><d:getlastmodified>?</d:getlastmodified>
        </d:prop></d:propstat></d:response>
        <d:response><d:href>/books/%E9%9B%AA%20A.txt</d:href><d:propstat><d:prop>
        <d:displayname>%E4%B9%A6%20A.txt</d:displayname>
        <d:getcontentlength>6</d:getcontentlength>
        <d:getlastmodified>Thu, 01 Jan 1970 00:00:01 GMT</d:getlastmodified>
        </d:prop></d:propstat></d:response>"""
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        @Volatile var created = false
        @Volatile var progress = ""
        @Volatile var progressStatus = Status.OK
        @Volatile var uploaded: ByteArray? = null

        override fun serve(session: IHTTPSession): Response {
            val headers = session.headers
            val size = headers["content-length"]?.toIntOrNull() ?: 0
            require(size in 0..4096)
            val data = ByteArray(size)
            DataInputStream(session.inputStream).readFully(data)
            val path = session.uri
            val depth = headers["depth"]
            val method = session.method
            val basic = headers["authorization"] == credentials.data
            val details = if (method == Method.PROPFIND) {
                val body = data.toString(Charsets.UTF_8)
                val kind = when {
                    !body.contains("resourcetype") -> "invalid"
                    body.contains("getlastmodified") -> "properties"
                    else -> "exists"
                }
                " $depth $kind"
            } else ""
            requests.add("$method $path$details auth=$basic")
            fun status(code: Status) = newFixedLengthResponse(code, "text/plain", "")
            if (!basic) return status(Status.UNAUTHORIZED)
            if (path == "/ci/bookProgress/雪 A_CI.json") {
                if (method == Method.GET) {
                    if (progressStatus != Status.OK) return status(progressStatus)
                    if (progress.isEmpty()) return status(Status.NOT_FOUND)
                    return newFixedLengthResponse(Status.OK, "application/json; charset=utf-8", progress)
                }
                if (upload && method == Method.PUT && headers["content-type"] == "application/json") {
                    progress = data.toString(Charsets.UTF_8)
                    writes.add(progress)
                    return status(Status.CREATED)
                }
            }
            if (method == Method.PROPFIND && path.startsWith("/ci/")) {
                return newFixedLengthResponse(Status.MULTI_STATUS, "application/xml",
                    """<d:multistatus xmlns:d="DAV:">${directory.replace("/books/", path)}</d:multistatus>""")
            }
            when (method) {
                Method.PROPFIND -> {
                    if (path != "/books/" && !(path == "/new/" && created)) return status(Status.NOT_FOUND)
                    val foreign = if (checkFailures)
                        """<d:response><d:href>https://other.invalid/books/not-ours/</d:href></d:response>""" else ""
                    val entries = if (depth == "1") directory + children + foreign else directory
                    return newFixedLengthResponse(Status.MULTI_STATUS, "application/xml",
                        """<d:multistatus xmlns:d="DAV:">$entries</d:multistatus>""")
                }
                Method.MKCOL -> if (path == "/new/") {
                    created = true
                    return status(Status.CREATED)
                }
                Method.PUT -> if (path == "/books/雪 A.txt" && headers["content-type"] == "application/octet-stream") {
                    uploaded = data
                    return status(Status.CREATED)
                }
                Method.GET -> if (path == "/books/雪 A.txt") {
                    val bytes = uploaded ?: return status(Status.NOT_FOUND)
                    return newFixedLengthResponse(Status.OK, "application/octet-stream",
                        bytes.inputStream(), bytes.size.toLong())
                }
                Method.DELETE -> if (path == "/books/雪 A.txt" && uploaded != null) {
                    uploaded = null
                    return status(Status.NO_CONTENT)
                }
                else -> Unit
            }
            return status(Status.NOT_FOUND)
        }
    }
    val cache = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val saved = File.createTempFile("offline-dav", ".txt", cache)
    try {
        server.start()
        val origin = "http://127.0.0.1:${server.listeningPort}"
        val root = WebDav("$origin/books/", credentials)
        check(!WebDav(root.path, Authorization("ci", "wrong")).check())
        check(root.check() && root.getWebDavFile()?.isDir == true)
        val files = root.listFiles()
        val rows = files.map {
            "${it.path.removePrefix(origin)}|${it.urlName}|${it.displayName}|${it.isDir}|${it.size}|${it.lastModify}"
        }
        assertEquals(listOf(
            "/books/sub/|/books/sub|sub|true|0|0",
            "/books/雪 A.txt|/books/雪 A.txt|书 A.txt|false|6|1000"
        ), rows)
        val folder = WebDav("$origin/new/", credentials)
        check(folder.makeAsDir() && folder.makeAsDir())
        val file = files.last()
        file.upload(payload)
        check(file.download().contentEquals(payload))
        saved.writeText("original")
        file.downloadTo(saved.path, false)
        assertEquals("original", saved.readText())
        file.downloadTo(saved.path, true)
        check(saved.readBytes().contentEquals(payload))
        check(file.delete() && !file.delete())
        val error = runCatching { file.downloadTo(saved.path, true) }.exceptionOrNull()
        check(error is WebDavException && error.message.orEmpty().contains("404"))
        check(saved.readBytes().contentEquals(payload))
        assertEquals(listOf(
            "PROPFIND /books/ 0 exists auth=false",
            "PROPFIND /books/ 0 exists", "PROPFIND /books/ 0 properties", "PROPFIND /books/ 1 properties",
            "PROPFIND /new/ 0 exists", "MKCOL /new/", "PROPFIND /new/ 0 exists",
            "PUT /books/雪 A.txt", "GET /books/雪 A.txt", "GET /books/雪 A.txt",
            "DELETE /books/雪 A.txt", "DELETE /books/雪 A.txt", "GET /books/雪 A.txt"
        ), requests.map { it.removeSuffix(" auth=true") })
        val webDav = requests.toList() + rows
        val progress = readerSync(origin, upload, checkFailures) { code, body ->
            server.progressStatus = code
            server.progress = body
        }
        val transfer = requests.filter { it.startsWith("GET /ci/") || it.startsWith("PUT /ci/") }
        val path = "/ci/bookProgress/雪 A_CI.json auth=true"
        val expected = if (upload) List(6) { listOf("GET $path", "PUT $path", "GET $path") }.flatten() else List(6) { "GET $path" }
        assertEquals(if (checkFailures) expected + List(5) { "GET $path" } else expected, transfer)
        assertEquals(if (upload) 6 else 0, writes.size)
        (webDav + transfer + progress + writes).joinToString("\n")
    } finally {
        server.stop()
        saved.delete()
    }
}

private suspend fun readerSync(
    origin: String, writing: Boolean, checkFailures: Boolean, serve: (Status, String) -> Unit
): List<String> {
    val prefs = InstrumentationRegistry.getInstrumentation().targetContext.defaultSharedPreferences
    val original = prefs.all
    check(original[PreferKey.webDavAccount] == null && original[PreferKey.webDavPassword] == null)
    val text = ReadBook.book
    val manga = ReadManga.book
    val book = Book(bookUrl = "https://offline.invalid/dav", name = "雪 A", author = "CI",
        durChapterIndex = 2, durChapterPos = 12, durChapterTime = 1700000000000L)
    val local = BookProgress(book)
    val remotes = if (writing) {
        listOf(null, local.copy(durChapterPos = 11, durChapterTime = Long.MAX_VALUE),
            local.copy(durChapterIndex = 1, durChapterPos = 99))
    } else {
        listOf(local, local.copy(durChapterPos = 13, durChapterTime = 0),
            local.copy(durChapterIndex = 3, durChapterPos = 0, durChapterTitle = "章😀"))
    }
    val results = mutableListOf<String>()
    try {
        check(prefs.edit().putString(PreferKey.webDavUrl, origin).putString(PreferKey.webDavDir, "ci")
            .putString(PreferKey.webDavAccount, "ci").putString(PreferKey.webDavPassword, "synthetic")
            .putBoolean(PreferKey.syncBookProgress, true).commit())
        AppWebDav.upConfig()
        check(AppWebDav.isOk)
        ReadBook.book = book
        ReadManga.book = book
        for (comic in listOf(false, true)) {
            for (remote in remotes) {
                serve(Status.OK, remote?.let { GSON.toJson(it) }.orEmpty())
                val events = LinkedBlockingQueue<String>()
                val newer: (BookProgress) -> Unit = { events.offer("new $it") }
                val upload: () -> Unit = { events.offer("upload") }
                val equal: () -> Unit = { events.offer("equal") }
                if (comic) ReadManga.syncProgress(newer, upload, equal)
                else ReadBook.syncProgress(newer, upload, equal)
                val event = events.poll(10, TimeUnit.SECONDS)
                val expected = when {
                    writing -> "upload"
                    remote == local -> "equal"
                    else -> "new $remote"
                }
                assertEquals(expected, event)
                assertEquals(local, BookProgress(book))
                if (writing) assertEquals(local, AppWebDav.getBookProgress(book))
                results.add("comic=$comic $event")
            }
        }
        if (checkFailures) {
            serve(Status.NOT_FOUND, "")
            check(AppWebDav.getBookProgress(book) == null)
            for (status in listOf(Status.FORBIDDEN, Status.INTERNAL_ERROR)) {
                serve(status, "")
                check(runCatching { AppWebDav.getBookProgress(book) }.exceptionOrNull() is WebDavException)
            }
            for (body in listOf("{", GSON.toJson(local.copy(author = "other")))) {
                serve(Status.OK, body)
                check(runCatching { AppWebDav.getBookProgress(book) }.isFailure)
            }
        }
        return results
    } finally {
        ReadBook.book = text
        ReadManga.book = manga
        val restore = prefs.edit().remove(PreferKey.webDavAccount).remove(PreferKey.webDavPassword)
        for (key in listOf(PreferKey.webDavUrl, PreferKey.webDavDir)) restore.putString(key, original[key] as? String)
        val sync = original[PreferKey.syncBookProgress] as? Boolean
        if (sync == null) restore.remove(PreferKey.syncBookProgress) else restore.putBoolean(PreferKey.syncBookProgress, sync)
        check(restore.commit())
        AppWebDav.upConfig()
    }
}
