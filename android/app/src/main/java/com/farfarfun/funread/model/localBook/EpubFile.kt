package com.farfarfun.funread.model.localBook

import android.graphics.BitmapFactory
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.utils.HtmlFormatter
import com.farfarfun.funread.utils.encodeURI
import com.farfarfun.funread.utils.isXml
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser
import org.jsoup.select.Elements
import java.io.InputStream
import java.net.URI
import java.net.URLDecoder
import java.io.IOException

class EpubFile(book: Book) : NativeDocument(book, epub = true) {
    companion object : BaseLocalBookParse(::EpubFile)

    private val contents by lazy {
        val urls = info.getJSONArray("contents")
        List(urls.length()) { urls.getString(it) }
    }

    private fun html(path: String) = resource(path)?.decodeToString() ?: throw IOException("无法读取 $path")

    private val positions by lazy {
        buildMap<String, Int> {
            for (index in contents.indices.reversed()) put(contents[index], index)
        }
    }

    override fun getContent(chapter: BookChapter): String? {
        val start = positions[chapter.url.substringBeforeLast("#")] ?: return null
        val next = positions[chapter.getVariable("nextUrl").substringBeforeLast("#")] ?: -1
        val range = epubResources(contents.size, start, next, !chapter.endFragmentId.isNullOrBlank())
        val elements = Elements()
        for (index in range[0] until range[1]) {
            val firstId = chapter.startFragmentId.takeIf { index == start }
            val lastId = chapter.endFragmentId.takeIf { index == next }
            elements.add(getBody(contents[index], firstId, lastId))
        }
        //title标签中的内容不需要显示在正文中，去除
        elements.select("title").remove()
        elements.select("[style*=display:none]").remove()
        elements.select("img[src=\"cover.jpeg\"]").forEachIndexed { i, it ->
            if (i > 0) it.remove()
        }
        elements.select("img").forEach {
            if (it.attributesSize() <= 1) {
                return@forEach
            }
            val src = it.attr("src")
            it.clearAttributes()
            it.attr("src", src)
        }
        val tag = Book.rubyTag
        if (book.getDelTag(tag)) {
            elements.select("rp, rt").remove()
        }
        val html = elements.outerHtml()
        return HtmlFormatter.formatKeepImg(html)
    }

    private fun getBody(path: String, startFragmentId: String?, endFragmentId: String?): Element {
        /**
         * <image width="1038" height="670" xlink:href="..."/>
         * ...titlepage.xhtml
         * 大多数epub文件的封面页都会带有cover，可以一定程度上解决封面读取问题
         */
        if (path.contains("titlepage.xhtml") ||
            path.contains("cover")
        ) {
            return Jsoup.parseBodyFragment("<img src=\"cover.jpeg\" />")
        }

        // Jsoup可能会修复不规范的xhtml文件 解析处理后再获取
        var bodyElement = Jsoup.parse(html(path)).body()
        bodyElement.children().run {
            select("script").remove()
            select("style").remove()
        }
        // 获取body对应的文本
        var bodyString = bodyElement.outerHtml()
        val originBodyString = bodyString
        /**
         * 某些xhtml文件 章节标题和内容不在一个节点或者不是兄弟节点
         * <div>
         *    <a class="mulu1>目录1</a>
         * </div>
         * <p>....</p>
         * <div>
         *    <a class="mulu2>目录2</a>
         * </div>
         * <p>....</p>
         * 先找到FragmentId对应的Element 然后直接截取之间的html
         */
        if (!startFragmentId.isNullOrBlank()) {
            bodyElement.getElementById(startFragmentId)?.outerHtml()?.let {
                val tagStart = it.substringBefore("\n")
                bodyString = tagStart + bodyString.substringAfter(tagStart)
            }
        }
        if (!endFragmentId.isNullOrBlank() && endFragmentId != startFragmentId) {
            bodyElement.getElementById(endFragmentId)?.outerHtml()?.let {
                val tagStart = it.substringBefore("\n")
                bodyString = bodyString.substringBefore(tagStart)
            }
        }
        //截取过再重新解析
        if (bodyString != originBodyString) {
            bodyElement = Jsoup.parse(bodyString).body()
        }
        /*选择去除正文中的H标签，部分书籍标题与阅读标题重复待优化*/
        val tag = Book.hTag
        if (book.getDelTag(tag)) {
            bodyElement.run {
                select("h1, h2, h3, h4, h5, h6").remove()
                //getElementsMatchingOwnText(chapter.title)?.remove()
            }
        }
        bodyElement.select("image").forEach {
            it.tagName("img", Parser.NamespaceHtml)
            it.attr("src", it.attr("xlink:href"))
        }
        bodyElement.select("img").forEach {
            val src = it.attr("src").trim().encodeURI()
            val href = path.encodeURI()
            val resolvedHref = URLDecoder.decode(URI(href).resolve(src).toString().replace("+", "%2B"), "UTF-8")
            it.attr("src", resolvedHref)
        }
        return bodyElement
    }

    override fun getImage(href: String): InputStream? =
        if (href.isBlank()) null else resource(href)?.inputStream()

    override fun upBookInfo() {
        writeJpeg { getImage("cover.jpeg")?.use { BitmapFactory.decodeStream(it) } }
        book.name = info.getString("title").ifEmpty { book.originName.replace(".epub", "") }
        info.getString("author").takeIf { it.isNotEmpty() }?.let { book.author = it }
        val desc = info.getString("description")
        if (desc.isNotEmpty()) book.intro = if (desc.isXml()) Jsoup.parse(desc).text() else desc
    }

    private fun resourceTitle(path: String, fallback: String) = try {
        Jsoup.parse(html(path)).selectFirst("title")?.text()?.ifBlank { fallback } ?: fallback
    } catch (_: IOException) {
        fallback
    }

    override fun getChapterList(): ArrayList<BookChapter> {
        val entries = info.getJSONArray("rows")
        val rows = ArrayList<BookChapter>(entries.length())
        val toc = !entries.getJSONObject(entries.length() - 1).isNull("title")
        for (i in 0 until entries.length()) {
            val entry = entries.getJSONObject(i)
            val url = entry.getString("url")
            val fallback = if (toc) "--卷首--" else if (i == 0) "封面" else ""
            val title = if (entry.isNull("title")) resourceTitle(url, fallback) else entry.getString("title")
            rows.add(BookChapter(bookUrl = book.bookUrl, url = url, title = title,
                startFragmentId = url.substringAfter("#", "").ifEmpty { null }, isVolume = entry.getBoolean("volume")))
        }
        return linkDocument(rows, mobi = false)
    }
}
