package com.farfarfun.funread

import com.farfarfun.funread.api.ImportOptions
import com.farfarfun.funread.api.externalImport
import com.farfarfun.funread.api.bookImports
import com.farfarfun.funread.api.dictImports
import com.farfarfun.funread.api.currentSubscription
import com.farfarfun.funread.api.deleteSubscription
import com.farfarfun.funread.api.lookupDictionary
import com.farfarfun.funread.api.moveSubscription
import com.farfarfun.funread.api.previewShelfLink
import com.farfarfun.funread.api.readImport
import com.farfarfun.funread.api.saveSubscription
import com.farfarfun.funread.api.replaceImports
import com.farfarfun.funread.api.rssImports
import com.farfarfun.funread.api.themeImports
import com.farfarfun.funread.api.tocImports
import com.farfarfun.funread.api.ttsImports
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import java.io.File
import kotlinx.coroutines.runBlocking
import okhttp3.ResponseBody.Companion.toResponseBody

internal fun checkRuleImports() = runBlocking {
    fun route(source: String) = externalImport(android.net.Uri.parse("funread://bookSource")
        .buildUpon().appendQueryParameter("src", source).build())
    check(route("content://ungranted/document") == null && route("file:///private.json") == null)
    check(route("legado://bookSource?src=file:///private.json") == null)
    check(route("https://example.invalid/list")?.second == "https://example.invalid/list")
    val name = "CI-import-${System.nanoTime()}"
    val url = "https://import.invalid/$name"
    val books = appDb.bookSourceDao
    val rss = appDb.rssSourceDao
    val dict = appDb.dictRuleDao
    val old = BookSource(bookSourceUrl = url, bookSourceName = "A", bookSourceGroup = "雪", customOrder = 79,
        enabled = false, enabledExplore = false, lastUpdateTime = 9)
    val feed = RssSource(sourceUrl = url, sourceName = "Old", sourceGroup = "Local", lastUpdateTime = 1)
    val options = ImportOptions(" 新 ", append = true, keepName = true, keepGroup = true, keepEnabled = true)
    val rule = DictRule(name = name, urlRule = "first")
    val other = rule.copy(name = "$name-new")
    check(books.getBookSourcePart(url) == null && rss.getByKey(url) == null)
    check(dict.getByName(name) == null && dict.getByName(other.name) == null)
    try {
        books.insert(old)
        val rows = bookImports.load("""[{"bookSourceUrl":"$url","lastUpdateTime":10},{"bookSourceUrl":"$url/2"}]""")
        check(rows.map { it.state } == listOf("更新", "新增") && rows.all { it.selected })
        val changed = bookImports.edit(rows.last(), """{"bookSourceUrl":"$url","lastUpdateTime":8}""")
        check(!changed.selected && changed.state == "已有")
        check(runCatching { bookImports.load("""[{"bookSourceUrl":"$url"},{}]""") }.isFailure)
        val merged = bookImports.merge(rows.first().item, books.getBookSourcePart(url), options)
        check(merged.bookSourceName == "A" && merged.bookSourceGroup == "雪,新" && merged.customOrder == 79)
        check(!merged.enabled && !merged.enabledExplore && rows.first().item.enabled)
        books.delete(old)
        check(runCatching { bookImports.save(rows, options) }.isFailure)
        check(books.getBookSourcePart(url) == null && books.getBookSourcePart("$url/2") == null)

        rss.insert(feed)
        val preview = rssImports.load("""{"sourceName":"new","sourceUrl":"$url","lastUpdateTime":2}""")
        rss.insert(feed.copy(sourceGroup = "改", enabled = false, customOrder = 44))
        rssImports.save(preview, options)
        val saved = checkNotNull(rss.getByKey(url))
        check(saved.sourceGroup == "改,新" && !saved.enabled && saved.customOrder == 44 && saved.sourceName == "Old")
        check(saved.lastUpdateTime == 2L && preview.single().item.sourceName == "new")
        check(runCatching { rssImports.save(preview, options) }.isFailure)

        val duplicate = dictImports.compare(listOf(other, other.copy(urlRule = "ignored")))
        check(runCatching { dictImports.save(duplicate, options) }.isFailure && dict.getByName(other.name) == null)
        val list = dictImports.compare(listOf(other, rule))
        dict.insert(rule.copy(urlRule = "concurrent"))
        check(runCatching { dictImports.save(list, options) }.isFailure)
        check(dict.getByName(other.name) == null && dict.getByName(name)?.urlRule == "concurrent")
        val update = dictImports.compare(listOf(rule)).single()
        check(!update.selected)
        update.selected = true
        dict.insert(rule.copy(urlRule = "newer"))
        val edited = dictImports.edit(update, GSON.toJson(rule.copy(urlRule = "draft")))
        check(runCatching { dictImports.save(listOf(edited), options) }.isFailure)
        val current = checkNotNull(dict.getByName(name))
        check(current.urlRule == "newer")
        check(lookupDictionary(current, "雪") { _, word -> word } == "雪")
        check(runCatching {
            lookupDictionary(current, "字典") { _, word ->
                dict.enable(name, false)
                word
            }
        }.isFailure)
        check(replaceImports.load("""{"replaceSummary":"旧","regex":"a","replacement":"b"}""").single().name == "旧")
        check(tocImports.load("""{"name":"中文","rule":"^第一"}""").single().item.rule == "^第一")
        val voices = ttsImports.load("""[{"name":"1","url":"$url","jsLib":"a","enabledCookieJar":true},
            {"name":"2","url":"$url"}]""")
        check(voices[0].item.id != voices[1].item.id)
        check(voices[0].item.jsLib == "a" && voices[0].item.enabledCookieJar == true)
        check(ttsImports.load("""[{"name":"CI","url":"$url","loginUi":[{"name":"雪"}]}]""")
            .single().item.loginUi.orEmpty().contains("雪"))

        val requests = mutableListOf<String>()
        val linked = readImport("""{"sourceUrls":["$url/one","$url/two"]}""", rssImports.decode,
            rssImports.sources, false) { path ->
            requests.add(path)
            val item = """{"sourceUrl":"$path","sourceName":"雪"}"""
            (if (requests.size == 1) item else "[$item]").toResponseBody()
        }
        check(requests == listOf("$url/one", "$url/two") && linked.map { it.sourceUrl } == requests)
        requests.clear()
        check(runCatching {
            readImport(url, dictImports.decode, null, true) { path ->
                requests.add(path)
                url.toResponseBody()
            }
        }.isFailure && requests == listOf(url))
    } finally {
        books.delete(old)
        rss.delete(url)
        dict.delete(rule, other)
    }

    val link = "https://${name.lowercase()}.invalid"
    val linkedBook = "$link/book"
    val direct = old.copy(bookSourceUrl = link, enabled = true)
    val search = appDb.searchBookDao
    check(books.getBookSourcePart(link) == null && search.getSearchBook(linkedBook) == null)
    try {
        books.insert(direct)
        var fetched = false
        check(runCatching {
            previewShelfLink(linkedBook) { _, item ->
                fetched = true
                books.delete(direct)
                item.copy(name = name)
            }
        }.isFailure)
        check(fetched && search.getSearchBook(linkedBook) == null)
    } finally {
        books.delete(direct)
        search.getSearchBook(linkedBook)?.let { search.delete(it) }
    }

    val dao = appDb.ruleSubDao
    val first = RuleSub(id = -System.nanoTime(), name = name, url = url, customOrder = -999)
    val second = first.copy(id = first.id - 1, url = "$url/second", customOrder = -998)
    check(dao.get(first.id) == null && dao.get(second.id) == null)
    try {
        dao.insert(first, second)
        val order = dao.all.map { it.id }
        moveSubscription(order, first.id, second.id)
        check(dao.all.map { it.id }.filter { it == first.id || it == second.id } == listOf(second.id, first.id))
        check(runCatching { moveSubscription(order, second.id, first.id) }.isFailure)
        check(runCatching { saveSubscription(first, name, second.url, 1) }.isFailure)
        val saved = checkNotNull(dao.get(saveSubscription(first, "订阅", url, 2)))
        check(currentSubscription(saved).customOrder == -998)
        check(runCatching { deleteSubscription(first) }.isFailure)
        check(runCatching { saveSubscription(first, name, url, 1) }.isFailure)
        deleteSubscription(saved)
        check(runCatching { saveSubscription(saved, name, url, 0) }.isFailure)
        check(dao.get(first.id) == null)
    } finally {
        dao.delete(first, second)
    }

    val file = File(ThemeConfig.configFilePath)
    val original = if (file.exists()) file.readBytes() else null
    val previous = ThemeConfig.configList.toList()
    val day = ThemeConfig.Config(name, false, "#112233", "#334455", "#556677", "#778899")
    val night = day.copy(isNightTheme = true)
    try {
        themeImports.save(themeImports.compare(listOf(day)), options)
        themeImports.save(themeImports.compare(listOf(night)), options)
        check(GSON.fromJsonArray<ThemeConfig.Config>(file.readText()).getOrThrow().single { it.themeName == name } == night)
        val bytes = file.readBytes()
        val bad = day.copy(themeName = "$name-invalid", primaryColor = "bad")
        check(runCatching { themeImports.save(themeImports.compare(listOf(day, bad)), options) }.isFailure)
        check(file.readBytes().contentEquals(bytes) && ThemeConfig.configList.last() == night)
    } finally {
        ThemeConfig.configList.clear()
        ThemeConfig.configList.addAll(previous)
        if (original == null) file.delete() else file.writeBytes(original)
    }
}
