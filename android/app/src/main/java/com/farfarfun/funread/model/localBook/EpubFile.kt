package com.farfarfun.funread.model.localBook

import android.graphics.BitmapFactory
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.utils.HtmlFormatter
import com.farfarfun.funread.utils.encodeURI
import com.farfarfun.funread.utils.isXml
import me.ag2s.epublib.domain.EpubBook
import me.ag2s.epublib.domain.Resource
import me.ag2s.epublib.domain.TOCReference
import me.ag2s.epublib.epub.EpubReader
import me.ag2s.epublib.util.zip.AndroidZipFile
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser
import org.jsoup.select.Elements
import java.io.InputStream
import java.net.URI
import java.net.URLDecoder
import java.nio.charset.Charset

class EpubFile(book: Book) : ParsedDocument(book) {
    companion object : BaseLocalBookParse(::EpubFile)

    private val mCharset = Charset.defaultCharset()
    private val archive: AndroidZipFile
    private val epubBook: EpubBook

    init {
        val descriptor = checkNotNull(BookHelp.getBookPFD(book)) { "无法读取 EPUB 书籍" }
        try {
            archive = AndroidZipFile(descriptor, book.originName)
            epubBook = EpubReader().readEpubLazy(archive, "utf-8")
        } catch (error: Throwable) {
            runCatching { descriptor.close() }.exceptionOrNull()?.let(error::addSuppressed)
            throw error
        }
    }

    override fun close() = archive.close()

    private val contents: List<Resource> by lazy { epubBook.contents }
    private val positions by lazy {
        buildMap<String, Int> {
            for (index in contents.indices.reversed()) put(contents[index].href, index)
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

    private fun getBody(res: Resource, startFragmentId: String?, endFragmentId: String?): Element {
        /**
         * <image width="1038" height="670" xlink:href="..."/>
         * ...titlepage.xhtml
         * 大多数epub文件的封面页都会带有cover，可以一定程度上解决封面读取问题
         */
        if (res.href.contains("titlepage.xhtml") ||
            res.href.contains("cover")
        ) {
            return Jsoup.parseBodyFragment("<img src=\"cover.jpeg\" />")
        }

        // Jsoup可能会修复不规范的xhtml文件 解析处理后再获取
        var bodyElement = Jsoup.parse(String(res.data, mCharset)).body()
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
            val href = res.href.encodeURI()
            val resolvedHref = URLDecoder.decode(URI(href).resolve(src).toString().replace("+", "%2B"), "UTF-8")
            it.attr("src", resolvedHref)
        }
        return bodyElement
    }

    override fun getImage(href: String): InputStream? {
        if (href == "cover.jpeg") return epubBook.coverImage?.inputStream
        val decoded = URLDecoder.decode(href.replace("+", "%2B"), "UTF-8")
        return epubBook.resources.getByHref(decoded)?.inputStream
    }

    override fun upBookInfo() {
        writeJpeg { epubBook.coverImage?.inputStream?.use { BitmapFactory.decodeStream(it) } }
        val metadata = epubBook.metadata
        book.name = metadata.firstTitle
        if (book.name.isEmpty()) {
            book.name = book.originName.replace(".epub", "")
        }

        if (metadata.authors.isNotEmpty()) {
            val author =
                metadata.authors[0].toString().replace("^, |, $".toRegex(), "")
            book.author = author
        }
        if (metadata.descriptions.isNotEmpty()) {
            val desc = metadata.descriptions[0]
            book.intro = if (desc.isXml()) {
                Jsoup.parse(metadata.descriptions[0]).text()
            } else {
                desc
            }
        }
    }

    private fun resourceTitle(resource: Resource, fallback: String): String {
        if (!resource.title.isNullOrEmpty()) return resource.title
        return try {
            Jsoup.parse(String(resource.data, mCharset)).selectFirst("title")?.text()?.ifBlank { fallback } ?: fallback
        } catch (_: java.io.IOException) {
            fallback
        }
    }

    override fun getChapterList(): ArrayList<BookChapter> {
        val rows = arrayListOf<BookChapter>()
        val refs = epubBook.tableOfContents.tocReferences
        if (refs.isNullOrEmpty()) {
            epubBook.spine.spineReferences.forEachIndexed { index, ref ->
                val resource = ref.resource ?: return@forEachIndexed
                rows.add(BookChapter(bookUrl = book.bookUrl, url = resource.href,
                    title = resourceTitle(resource, if (index == 0) "封面" else "")))
            }
        } else {
            val stack = ArrayDeque<TOCReference>()
            stack.addAll(refs.asReversed())
            while (stack.isNotEmpty()) {
                val ref = stack.removeLast()
                val children = ref.children.orEmpty()
                stack.addAll(children.asReversed())
                if (ref.resource == null) continue
                if (rows.isEmpty()) {
                    val first = ref.completeHref.substringBeforeLast("#")
                    for (resource in contents) {
                        if (resource.href == first) break
                        if (!resource.mediaType.toString().contains("htm")) continue
                        rows.add(BookChapter(bookUrl = book.bookUrl, url = resource.href,
                            title = resourceTitle(resource, "--卷首--"),
                            startFragmentId = resource.href.substringAfter("#", "").ifEmpty { null }))
                    }
                }
                rows.add(BookChapter(bookUrl = book.bookUrl, url = ref.completeHref, title = ref.title.orEmpty(),
                    startFragmentId = ref.fragmentId, isVolume = children.isNotEmpty()))
            }
        }
        return linkDocument(rows, mobi = false)
    }
}
