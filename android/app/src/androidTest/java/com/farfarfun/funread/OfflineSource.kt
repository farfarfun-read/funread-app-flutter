package com.farfarfun.funread

import androidx.test.core.app.ActivityScenario
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.utils.eventObservable
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.rule.BookInfoRule
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.data.entities.rule.SearchRule
import com.farfarfun.funread.data.entities.rule.TocRule
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.model.analyzeRule.RuleData
import com.farfarfun.funread.model.analyzeRule.RuleDataInterface
import com.farfarfun.funread.model.webBook.BookChapterList
import com.farfarfun.funread.model.webBook.BookContent
import com.farfarfun.funread.model.webBook.BookInfo
import com.farfarfun.funread.model.webBook.BookList
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.HtmlFormatter
import fi.iki.elonen.NanoHTTPD
import java.io.DataInputStream
import java.util.concurrent.ConcurrentLinkedQueue
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue

// The same test APK passes fixed response bodies to both versions with radios off.
internal fun offlineSource(): String = runBlocking(IO) {
    val origin = "https://source.invalid"
    val source = BookSource(
        bookSourceUrl = origin, bookSourceName = "离线规则",
        ruleSearch = SearchRule(
            bookList = "@CSS:article", name = "@CSS:b@text", author = "@CSS:i@text",
            bookUrl = "@CSS:a@href"
        ),
        ruleBookInfo = BookInfoRule(
            name = "//h1/text()", author = "//em/text()", intro = "//p/text()",
            tocUrl = "//a/@href", canReName = "1"
        ),
        ruleToc = TocRule(
            chapterList = "$.items[*]", chapterName = "$.name", chapterUrl = "$.link",
            formatJs = "index + '-' + title"
        ),
        ruleContent = ContentRule(content = "@CSS:main@html")
    )
    val query = "$origin/search"
    val html = """
        <article><b>雪</b><i>作者：甲</i><a href="/book">读</a></article>
        <article><b>山</b><i>乙</i><a href="/other">读</a></article>
        <article><b>重复</b><i>丙</i><a href="/book">读</a></article>
    """.trimIndent()
    val result = StringBuilder()
    val optionSeparator = java.util.regex.Pattern.compile("\\s*,\\s*(?=\\{)")
    for (space in listOf("", " ", "\n", "\t", "　", "\u00a0", "\u0085", "\u200b")) {
        for (start in listOf("a,1", "章😀", "a,{old}", "x=3,")) {
            val url = "$origin/$start$space,$space{header:{a:1}}"
            val chapter = BookChapter(url = url, title = "Title", baseUrl = origin)
            val match = optionSeparator.matcher(url)
            val expected = if (match.find()) url.take(match.start()) + "," + url.substring(match.end()) else url
            assertEquals(expected, chapter.getAbsoluteURL())
            result.appendLine(chapter.getAbsoluteURL())
        }
    }
    // The original APK has a second, defaulted Regex argument.
    val legacyFormat = HtmlFormatter::class.java.declaredMethods.firstOrNull { it.name == "format\$default" }
    for (raw in listOf("<p>雪&nbsp;&nbsp;风</p>尾", "<h１>标题</h１>甲", " <img src='a.jpg'>",
        "\u3000<br/>甲&thinsp;\u200d乙\r\n \t丁", "A<!--<p>-->B", "　", "\n\n", "a\u0085\n\u2028b",
        "甲<h٢>乙</h𝟙>丙<hr>丁", "<h²>甲</hⅣ>乙", "甲<h\u200D２>乙</h&zwj;２>丙",
        "\uD800<b>雪</b><img alt='\uDC00'>", "<h\uD800>甲</h\uDC00>")) {
        val plain = if (legacyFormat == null) {
            HtmlFormatter.format(raw)
        } else {
            legacyFormat.invoke(null, HtmlFormatter, raw, null, 2, null) as String
        }
        // A UTF-8 snapshot would replace lone surrogates.
        result.appendLine(listOf(plain, HtmlFormatter.formatKeepImg(raw)).map { text -> text.map { it.code } })
    }
    for (label in listOf("雪　作者：甲", "作者：　甲 著", " 作\t者:乙", "山 张三 著", "作者传", "　甲 作 者\u2028乙")) {
        result.appendLine(listOf(BookHelp.formatBookName(label), BookHelp.formatBookAuthor(label)))
    }
    val data = RuleData()
    val analyzer = AnalyzeRule(data, source).setContent(html, query)
    analyzer.put("marker", "雪😀")
    for (rule in listOf("@get:{marker}", "{{1+2}}@GET:{marker}", "@CSS:b@text##雪##风",
        "{{@CSS:b@text}}@get:{marker}", "@get:{later}{{java.put('later', '已修改')}}",
        "{{'abc'}}##(b)##[\$1]", "@CSS:i@text##作者：##", "{{'雪'}}##雪##@get:{marker}",
        "{{'a雪b雪'}}##雪##风###", "{{'a雪b雪'}}##空##风###", "{{'a雪b雪'}}##雪##风",
        "{{'a雪b雪'}}##(雪)##[\$1]###", "{{'a雪b雪'}}##雪####", "{{'aa'}}##a##\$0",
        "@CSS:b@text@put:{\"saved\":\"@CSS:i@text\"}", "@get:{saved}",
        "@PUT:{more:'@CSS:b@text'}@get:{more}", "@put:{\"dup\":\"@CSS:b@text\"}@put:{\"dup\":\"@CSS:i@text\"}@get:{dup}",
        "tag.article[-1:0]@tag.b@text", "tag.article[!1]@tag.i@text", "tag.article.2:0@tag.b@text")) {
        result.appendLine(listOf(rule, analyzer.getString(rule)))
    }
    for (rule in listOf("\$１", "\$1٢", "\$𝟙", "##\$𝟙", "{{'\$𝟙'}}", "@get:{marker}\$２")) {
        result.appendLine(runCatching { analyzer.getString(rule) }.getOrElse { it.javaClass.name })
    }
    val url = AnalyzeUrl(query, source = source, ruleData = data)
    for (rule in listOf("@CSS:b@text%%i@text", "//b/text()%%//i/text()", "tag.a@href%%tag.b@text")) {
        result.appendLine(listOf(rule, analyzer.getStringList(rule)))
    }
    val jsonRules = AnalyzeRule(data, source).setContent("""{"a":[1,2],"b":[3,4,5],"c":[6]}""", query)
    val combined = "$.a[*]%%$.b[*]%%$.c[*]"
    assertEquals(listOf("1", "3", "6", "2", "4"), jsonRules.getStringList(combined))
    result.appendLine(jsonRules.getElements(combined))
    val hits = BookList.analyzeBookList(source, data, url, query, html)
    assertEquals(listOf("雪", "山"), hits.map { it.name })
    assertEquals("$origin/book", hits.first().bookUrl)
    for (row in hits) result.appendLine(listOf(row.name, row.author, row.bookUrl))
    source.ruleSearch!!.bookList = "-@CSS:article"
    val explore = BookList.analyzeBookList(source, data, url, query, html, isSearch = false)
    assertEquals(listOf("山", "雪"), explore.map { it.name })
    result.appendLine(explore.map { it.bookUrl })

    val book = hits.first().toBook()
    val info = """<h1>雪国</h1><em>作者：甲</em><p>简介😀</p><a href="/toc">目录</a>"""
    BookInfo.analyzeBookInfo(source, book, book.bookUrl, book.bookUrl, info, canReName = true)
    assertEquals("雪国", book.name)
    assertEquals("甲", book.author)
    assertEquals("$origin/toc", book.tocUrl)
    result.appendLine(listOf(book.name, book.author, book.intro, book.tocUrl))

    val chapterNames = listOf("第12章 山", "第六回 [附]𠮷雪", "第2节 甲:乙", "第三话 雪", "第7章 终")
    val chapters = chapterNames.map { BookChapter(title = it) }
    for (title in listOf("第١２章 旧", "第𝟙话 𠮷雪", "1、2、甲:乙", "第\u00a0七章 旧", "𠮷雪", "[注]雪（终）")) {
        result.appendLine(BookHelp.getDurChapter(2, title, chapters, chapters.size))
    }
    val toc = """{"items":[{"name":"旧标题","link":"/1"},{"name":"第二章","link":"/2"},
        {"name":"第一章","link":"/1"},{"name":"第三章","link":"/3"}]}"""
    for (inverse in listOf(false, true)) for (reverse in listOf(false, true)) {
        source.ruleToc!!.chapterList = if (inverse) "-$.items[*]" else "$.items[*]"
        book.setReverseToc(reverse)
        val list = BookChapterList.analyzeChapterList(source, book, book.tocUrl, book.tocUrl, toc)
        val titles = if (inverse) listOf("旧标题", "第二章", "第三章") else listOf("第三章", "第一章", "第二章")
        val expected = if (reverse) titles else titles.reversed()
        assertEquals(expected.mapIndexed { i, title -> "${i + 1}-$title" }, list.map { it.title })
        result.appendLine(list.map { listOf(it.index, it.title, it.url) })
        result.appendLine(listOf(book.latestChapterTitle, book.durChapterTitle, book.totalChapterNum))
        result.appendLine(BookHelp.getDurChapter(1, "第二章", list, 3))
        val body = """<main><p>雪 &amp; 风</p><p>文字😀</p><img src="/snow.png"></main>"""
        val text = BookContent.analyzeContent(
            source, book, list.first(), "$origin/1", "$origin/1", body, "/2", needSave = false
        )
        assertTrue("文字😀" in text && "snow.png" in text)
        result.appendLine(text)
    }
    result.appendLine(variableStorage())
    result.appendLine(pagedBookSource())
    result.appendLine(offlineCache())
    result.toString()
}

private fun variableStorage(): String {
    val origin = "https://variables.invalid"
    val book = Book(bookUrl = "$origin/book")
    val chapter = BookChapter(bookUrl = book.bookUrl, url = "$origin/c")
    val article = RssArticle(origin = origin, link = "$origin/a")
    val rows = listOf<RuleDataInterface>(book, chapter, article)
    val key = "ci-variable"
    check(rows.all { it.getBigVariable(key) == null })
    val large = "😀".repeat(5000)
    val small = "雪" + large.drop(2)
    return try {
        for ((index, row) in rows.withIndex()) {
            row.putVariable(key, small)
            assertEquals(small, row.variableMap[key])
            assertEquals(null, row.getBigVariable(key))
            row.putVariable(key, large)
            assertEquals(false, row.variableMap.containsKey(key))
            assertEquals(large, row.getBigVariable(key))
            row.putVariable(key, "small $index")
            assertEquals(null, row.getBigVariable(key))
            row.putVariable(key, large + index)
        }
        val restored = listOf<RuleDataInterface>(book.copy(), chapter.copy(), article.copy())
        restored.mapIndexed { i, row ->
            assertEquals(large + i, row.getVariable(key))
            row.putVariable(key, null)
            assertEquals("", row.getVariable(key))
            assertEquals(null, rows[i].getBigVariable(key))
            row.variableMap.size
        }.toString()
    } finally {
        rows.forEach { it.putVariable(key, null) }
    }
}

private suspend fun pagedBookSource(): String {
    val requests = ConcurrentLinkedQueue<String>()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            val path = session.uri
            requests.add("$path ${session.headers["x-fixture"]}")
            val body = when (path) {
                "/query" -> session.queryParameterString.orEmpty()
                "/form", "/body" -> {
                    val size = session.headers["content-length"]?.toIntOrNull() ?: 0
                    if (session.method != Method.POST || size !in 0..1024) {
                        return newFixedLengthResponse(Response.Status.BAD_REQUEST, "text/plain", "invalid form")
                    }
                    val data = ByteArray(size)
                    DataInputStream(session.inputStream).readFully(data)
                    val text = data.toString(Charsets.UTF_8)
                    if (path == "/form") text else session.headers["content-type"]?.substringBefore(';') + "|" + text
                }
                "/slow", "/fast" -> {
                    if (path == "/slow") Thread.sleep(120)
                    val label = if (path == "/slow") "中" else "尾"
                    """<li><a href="/chapter$path">$label</a></li><main><p>$label</p></main>
                        <a class="next" href="/unexpected">忽略</a>"""
                }
                "/empty" -> "<main>无结果</main>"
                "/search/2" -> """<article><b>山海</b><i>作者：甲</i><a href="/book">阅读</a></article>"""
                "/book" -> """<h1>山海</h1><em>甲 著</em><a href="/toc">目录</a>"""
                "/toc" -> """<li data-vip="YES" data-pay="no"><a href="/one">第一章</a></li>
                    <a class="next" href="/toc2">后页</a>"""
                "/toc2" -> """<li data-vip="false" data-pay="1"><a href="/two">第二章</a></li>
                    <a class="next" href="/toc">首页</a>"""
                "/one" -> """<main><p>风😀</p></main><a class="next" href="/one-2">继续</a>"""
                "/one-2" -> """<main><p>花𠮷</p></main><a class="next" href="/two">下章</a>"""
                else -> return newFixedLengthResponse(Response.Status.NOT_FOUND, "text/plain", "unexpected $path")
            }
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", body)
        }
    }
    server.start()
    val origin = "http://127.0.0.1:${server.listeningPort}"
    val source = BookSource(
        bookSourceUrl = origin, bookSourceName = "Fixture", searchUrl = "$origin/<first,search>/{{page}}",
        header = """{"X-Fixture":"local"}""", loginCheckJs = "result",
        ruleSearch = SearchRule(bookList = "@CSS:article", name = "@CSS:b@text",
            author = "@CSS:i@text", bookUrl = "@CSS:a@href"),
        ruleBookInfo = BookInfoRule(name = "//h1/text()", author = "//em/text()", tocUrl = "//a/@href"),
        ruleToc = TocRule(chapterList = "@CSS:li", chapterName = "@CSS:a@text",
            chapterUrl = "@CSS:a@href", isVip = "@CSS:li@data-vip", isPay = "@CSS:li@data-pay",
            nextTocUrl = "@CSS:a.next@href"),
        ruleContent = ContentRule(content = "@CSS:main@html", nextContentUrl = "@CSS:a.next@href")
    )
    try {
        val hit = WebBook.searchBookAwait(source, "山海", page = 2).single()
        assertEquals("山海", hit.name)
        assertEquals("甲", hit.author)
        val book = WebBook.getBookInfoAwait(source, hit.toBook())
        assertEquals("$origin/toc", book.tocUrl)
        val chapters = WebBook.getChapterListAwait(source, book).getOrThrow()
        assertEquals(listOf("第一章", "第二章"), chapters.map { it.title })
        assertEquals(listOf(true, false), chapters.map { it.isVip })
        assertEquals(listOf(false, true), chapters.map { it.isPay })
        val first = chapters.first()
        try {
            val body = WebBook.getContentAwait(source, book, first, chapters.last().url)
            check("风😀" in body && "花𠮷" in body)
            assertEquals(body, BookHelp.getContent(book, first))
            val expected = listOf("/search/2", "/book", "/toc", "/toc2", "/one", "/one-2")
            assertEquals(expected.map { "$it local" }, requests.toList())
            requests.clear()
            val parallel = """<li><a href="/chapter">首</a></li><main><p>首</p></main>
                <a class="next" href="/slow">中</a><a class="next" href="/fast">尾</a>"""
            val multi = BookChapterList.analyzeChapterList(source, book.copy(), origin, origin, parallel)
            assertEquals(listOf("首", "中", "尾"), multi.map { it.title })
            val paged = BookContent.analyzeContent(source, book, first, origin, origin, parallel, "$origin/fast", false)
            assertEquals("首中尾", paged.filterNot { it.isWhitespace() })
            assertEquals(listOf("/fast local", "/fast local", "/slow local", "/slow local"), requests.sorted())
            assertEquals(body, BookHelp.getContent(book, first))
            requests.clear()
            val forms = listOf("", ",\"charset\":\"UTF-8\"").map { charset ->
                val url = """$origin/form,{"method":"POST","body":"&&x=%2f&雪=a b+&b=YQ=="$charset}"""
                AnalyzeUrl(url, source = source).getStrResponseAwait().body
            }
            val tail = "&%E9%9B%AA=a+b%2B&b=YQ%3D%3D"
            assertEquals(listOf("x=%2f$tail", "x=%252f$tail"), forms)
            val bodies = listOf(
                Triple("x=雪 甲", null, "application/x-www-form-urlencoded|x=%E9%9B%AA+%E7%94%B2"),
                Triple("x=雪 甲", "text/plain", "text/plain|x=雪 甲"),
                Triple("{bad}", null, "application/json|{bad}"),
                Triple("[1,2]", null, "application/json|[1,2]"),
                Triple("<a/>", null, "application/json|<a/>"),
                Triple("<a/>", "application/xml", "application/xml|<a/>"),
                Triple("", "text/plain", "application/x-www-form-urlencoded|")
            ).map { (text, type, expectedBody) ->
                val options = JSONObject().put("method", "post").put("body", text)
                if (type != null) options.put("headers", JSONObject().put("Content-Type", type))
                val request = AnalyzeUrl("$origin/body,$options", source = source)
                val response = request.getStrResponseAwait().body
                assertEquals(expectedBody, response)
                request.getResponseAwait().use { assertEquals(expectedBody, it.body.string()) }
                response
            }
            val webPost = JSONObject().put("method", "POST").put("body", "key=雪")
                .put("headers", JSONObject().put("Content-Type", "text/plain"))
                .put("webView", true).put("webJs", "document.body.textContent")
            val prefetch = AnalyzeUrl("$origin/body,$webPost", source = source).getStrResponseAwait().body
            assertEquals("application/json|key=雪", prefetch)
            val query = AnalyzeUrl("$origin/query?word=雪 甲&symbol=%2B&x=a+b", source = source)
                .getStrResponseAwait().body
            assertEquals("word=%E9%9B%AA%20%E7%94%B2&symbol=%2B&x=a+b", query)
            val report = listOf(requests.toList(), book.name, book.author, chapters.map { it.title }, body, multi.map { it.title }, paged, forms, bodies, prefetch, query)
            return report.toString() + "\n" + checkService(source, requests, expected)
        } finally {
            BookHelp.clearCache(book)
        }
    } finally {
        server.stop()
    }
}

private fun checkService(
    source: BookSource, requests: ConcurrentLinkedQueue<String>, full: List<String>
): String = buildString {
    val url = source.bookSourceUrl
    val dao = appDb.bookSourceDao
    check(!dao.has(url) && !Debug.isChecking)
    val flags = sourceCheckFlags()
    val timeout = CheckSource.timeout
    val done = LinkedBlockingQueue<Int>()
    try {
        setupSourceChecks(30000L, List(5) { true })
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            scenario.onActivity { host ->
                eventObservable<Int>(EventBus.CHECK_SOURCE_DONE).observe(host) { done.add(it) }
            }
            fun runCheck(search: String?, explore: String?, paths: List<String>, groups: Set<String>) {
                val input = source.copy(
                    searchUrl = search, exploreUrl = explore, bookUrlPattern = "never-match",
                    bookSourceGroup = "保留,搜索目录失效,校验超时,发现正文失效",
                    bookSourceComment = "// Error: 旧错误\n\n备注😀", respondTime = -1
                )
                dao.insert(input)
                val part = checkNotNull(dao.getBookSourcePart(url))
                requests.clear()
                scenario.onActivity { CheckSource.start(it, listOf(part)) }
                assertEquals(0, done.poll(40, TimeUnit.SECONDS))
                check(!Debug.isChecking)
                val result = checkNotNull(dao.getBookSource(url))
                val message = Debug.debugMessageMap[url].orEmpty()
                assertEquals(message, paths.map { "$it local" }, requests.toList())
                assertEquals(message, groups + "保留", result.bookSourceGroup.orEmpty().split(',').toSet())
                val failure = groups.any { "失效" in it }
                assertTrue(result.respondTime >= 0)
                assertEquals(failure, result.respondTime >= CheckSource.timeout)
                val reason = result.getInvalidGroupNames()
                val status = if (failure) "校验失败:$reason" else "校验成功"
                assertTrue(message, message.endsWith(status))
                assertEquals(if (failure) "// Error: $reason\n\n备注😀" else "备注😀", result.bookSourceComment)
                appendLine(listOf(requests.toList(), result.bookSourceGroup, result.bookSourceComment, status))
            }
            runCheck(" ", "无链接", emptyList(), setOf("搜索链接规则为空", "发现规则为空"))
            runCheck("$url/empty", "空::$url/empty", listOf("/empty", "/empty"), setOf("搜索失效", "发现失效"))
            runCheck("$url/search/2", null, full, emptySet())
            CheckSource.checkInfo = false
            runCheck("$url/search/2", "分类::$url/search/2", listOf("/search/2", "/search/2"), emptySet())
        }
    } finally {
        setupSourceChecks(timeout, flags)
        Debug.debugMessageMap.remove(url)
        dao.delete(url)
    }
}
