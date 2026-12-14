package com.farfarfun.funread

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.script.rhino.runScriptWithContext
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.DataInputStream
import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.coroutines.EmptyCoroutineContext

internal fun offlineScriptHttp() = runScriptWithContext(EmptyCoroutineContext) { networkCases() }

@Suppress("DEPRECATION")
private fun networkCases(): String = buildString {
    val requests = ConcurrentLinkedQueue<String>()
    val script = "var sample = '雪😀';"
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            val path = session.uri
            val header = session.headers["x-fixture"].orEmpty()
            val body = if (session.method == Method.POST) {
                val size = session.headers["content-length"]?.toIntOrNull() ?: 0
                require(size in 1..1024)
                val data = ByteArray(size)
                DataInputStream(session.inputStream).readFully(data)
                data.toString(Charsets.UTF_8)
            } else ""
            requests.add("${session.method} $path [$header] $body")
            // NanoHTTPD can gzip a HEAD body into the next keep-alive response.
            if (session.method == Method.HEAD) {
                return newFixedLengthResponse(Response.Status.OK, "application/octet-stream", "").apply {
                    addHeader("X-Answer", "fixture")
                }
            }
            if (path == "/redirect") {
                return newFixedLengthResponse(Response.Status.REDIRECT, "text/plain", "redirect").apply {
                    addHeader("Location", "/target")
                }
            }
            val payload = when (path) {
                "/script.js" -> script
                "/slow" -> {
                    Thread.sleep(100)
                    "slow"
                }
                "/post" -> body
                else -> path
            }
            return newFixedLengthResponse(Response.Status.OK, "text/plain; charset=utf-8", payload).apply {
                addHeader("X-Answer", "fixture")
            }
        }
    }
    server.start()
    val origin = "http://127.0.0.1:${server.listeningPort}"
    val source = BookSource(bookSourceUrl = origin, bookSourceName = "Local fixture",
        header = """{"X-Fixture":"source"}""", enabledCookieJar = false)
    val js: JsExtensions = source
    val analyzer = AnalyzeRule(source = source)
    fun rhino(code: String, value: String) = analyzer.evalJS("java.$code", value).toString()
    fun verify(key: String, expected: Any?, actual: Any?) {
        assertEquals(key, expected, actual)
        appendLine("$key=$actual")
    }
    val tag = "https://ci-cookie.invalid"
    val url = "$origin/script.js"
    val fileKey = js.md5Encode16(url)
    val hexUrl = """$origin/hex,{"type":"b.in+"}"""
    val hexKey = js.md5Encode16(hexUrl)
    try {
        verify("ajax", "/one", js.ajax("$origin/one"))
        verify("ajax.list", "/two", js.ajax(listOf("$origin/two", "$origin/ignored")))
        verify("ajax.rhino", "/one", rhino("ajax(result)", "$origin/one"))
        val batch = js.ajaxAll(arrayOf("$origin/slow", "$origin/fast", "$origin/fast"))
        verify("ajaxAll", listOf("slow", "/fast", "/fast"), batch.map { it.body })
        verify("ajaxAll.empty", 0, js.ajaxAll(emptyArray()).size)
        verify("ajaxAll.rhino", "/fast", rhino("ajaxAll([result])[0].body()", "$origin/fast"))
        val response = js.connect("$origin/redirect")
        verify("connect", "/target", response.body)
        verify("connect.final", "/target", response.url.removePrefix(origin))
        val custom = js.connect("$origin/custom", """{"X-Fixture":"override"}""")
        verify("connect.custom", 200, custom.code())
        verify("connect.header", "fixture", custom.headers()["X-Answer"])
        verify("connect.rhino", "/target", rhino("connect(result).body()", "$origin/redirect"))
        verify("connect.rhino.header", "/custom", rhino("""connect(result,'{"X-Fixture":"rhino"}').body()""", "$origin/custom"))
        val headers = mapOf("X-Fixture" to "explicit")
        val redirect = js.get("$origin/redirect", headers)
        verify("get", 301, redirect.statusCode())
        verify("get.location", "/target", redirect.header("Location"))
        val head = js.head("$origin/head", headers)
        verify("head", "fixture", head.header("X-Answer"))
        verify("head.body", "", head.body())
        verify("post", "a=b%20c&x=+", js.post("$origin/post", "a=b%20c&x=+", headers).body())
        for (method in listOf("get", "head", "post")) {
            val args = if (method == "post") "result,'x=1',{}" else "result,{}"
            verify("$method.rhino", "200", rhino("$method($args).statusCode().toString()", "$origin/$method"))
        }
        require(js.getCookie(tag).isEmpty())
        CookieStore.setCookie(tag, "ci=one; token=abc==")
        verify("cookie", "ci=one; token=abc==", js.getCookie(tag))
        verify("cookie.key", "abc==", js.getCookie(tag, "token"))
        verify("cookie.missing", "", js.getCookie(tag, "absent"))
        verify("cookie.rhino", "one", rhino("getCookie(result, 'ci')", tag))
        verify("cookie.rhino.all", "ci=one; token=abc==", rhino("getCookie(result)", tag))
        verify("download.hex", "", js.downloadFile("41", "$origin/noType"))
        val hexPath = js.downloadFile("41ff", hexUrl)
        verify("download.suffix", true, hexPath.endsWith("$hexKey.bin"))
        verify("download.bytes", listOf<Byte>(65, -1), js.readFile(hexPath)?.toList())
        val path = js.downloadFile(url)
        verify("download", true, path.endsWith("$fileKey.js"))
        verify("download.text", script, js.readTxtFile(path))
        verify("cache.first", script, js.cacheFile(url, 60))
        verify("cache.again", script, js.cacheFile(url))
        verify("import", script, js.importScript(url))
        verify("import.rhino", script, rhino("importScript(result)", url))
        verify("cache.requests", 2, requests.count { " /script.js " in it })
        js.deleteFile(path)
        verify("cache.missing", script, js.cacheFile(url))
        verify("cache.redownload", 3, requests.count { " /script.js " in it })
        verify("cache.rhino", script, rhino("cacheFile(result)", url))
        verify("cache.rhino.ttl", script, rhino("cacheFile(result, 60)", url))
        verify("cache.rhino.hits", 3, requests.count { " /script.js " in it })
        verify("download.rhino", true, rhino("downloadFile(result)", url) == path)
        verify("download.rhino.requests", 4, requests.count { " /script.js " in it })
        verify("download.rhino.text", script, js.readTxtFile(path))
        verify("download.rhino.hex", true, rhino("downloadFile('0042', result)", hexUrl) == hexPath)
        verify("download.rhino.bytes", listOf<Byte>(0, 66), js.readFile(hexPath)?.toList())
        check(requests.any { it.startsWith("GET /custom [rhino]") })
        check(requests.any { it.startsWith("GET /custom [override]") })
        check(requests.any { it.startsWith("GET /one [source]") })
        check(requests.none { "/ignored" in it })
        requests.sorted().forEach { appendLine(it) }

        // WebView may independently request a favicon. Compare results, not those incidental loads.
        val web = AnalyzeRule()
        val html = """<p id="ci">&quot;雪😀&quot;</p>"""
        val text = "document.getElementById('ci').textContent"
        verify("webView.quotes", "\"雪😀\"", web.webView(html, origin, text))
        val page = "<html><head></head><body>$html</body></html>"
        verify("webView.html", page.replace("&quot;", "\""), web.webView(html, origin, null))
        verify("webView.rhino", "/page", web.evalJS(
            "java.webView(null, result, 'document.body.textContent')", "$origin/page").toString())
        val resource = "<script src='/script.js'></script>"
        val matchScript = ".*/script[.]js"
        val navigate = "location.href='/done?x=2'"
        val matchNext = ".*/done[?]x=2"
        for (rhino in listOf(false, true)) {
            val scriptUrl = if (rhino) web.evalJS(
                """java.webViewGetSource("$resource", result, null, "$matchScript")""", origin
            ).toString() else web.webViewGetSource(resource, origin, null, matchScript)
            verify("webViewGetSource.$rhino", true, scriptUrl == "$origin/script.js")
            val next = if (rhino) web.evalJS(
                """java.webViewGetOverrideUrl("<p>test</p>", result, "$navigate", "$matchNext")""", origin
            ).toString() else web.webViewGetOverrideUrl("<p>test</p>", origin, navigate, matchNext)
            verify("webViewGetOverrideUrl.$rhino", true, next == "$origin/done?x=2")
        }
    } finally {
        server.stop()
        CookieStore.removeCookie(tag)
        CacheManager.delete(fileKey)
        js.deleteFile("$fileKey.js")
        js.deleteFile("$hexKey.bin")
    }
}
