package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.lib.webdav.WebDavException
import fi.iki.elonen.NanoHTTPD
import fi.iki.elonen.NanoHTTPD.Response.Status
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import java.io.DataInputStream
import java.io.File
import java.util.concurrent.ConcurrentLinkedQueue

internal fun offlineWebDav(): String = runBlocking(Dispatchers.IO) {
    val credentials = Authorization("ci", "synthetic")
    val requests = ConcurrentLinkedQueue<String>()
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
            when (method) {
                Method.PROPFIND -> {
                    if (path != "/books/" && !(path == "/new/" && created)) return status(Status.NOT_FOUND)
                    val entries = if (depth == "1") directory + children else directory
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
        (requests.toList() + rows).joinToString("\n")
    } finally {
        server.stop()
        saved.delete()
    }
}
