package com.farfarfun.funread.model.localBook

import android.graphics.BitmapFactory
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.lib.mobi.KF6Book
import com.farfarfun.funread.lib.mobi.KF8Book
import com.farfarfun.funread.lib.mobi.MobiBook
import com.farfarfun.funread.lib.mobi.MobiReader
import com.farfarfun.funread.lib.mobi.entities.TOC
import com.farfarfun.funread.utils.HtmlFormatter
import org.jsoup.Jsoup
import java.io.InputStream

class MobiFile(book: Book) : ParsedDocument(book) {
    companion object : BaseLocalBookParse(::MobiFile) {
        private val xmlDeclarationRegex = "<\\?xml[^>]*>".toRegex()
        private val doctypeDeclarationRegex = "<!DOCTYPE[^>]*>".toRegex()
    }

    private val mobiBook: MobiBook = MobiReader().readMobi(
        checkNotNull(BookHelp.getBookPFD(book)) { "无法读取 MOBI 书籍" }
    )

    override fun close() = mobiBook.close()

    override fun getChapterList(): ArrayList<BookChapter> {
        val rows = arrayListOf<BookChapter>()
        fun preface(href: String, html: String) {
            val title = Jsoup.parse(html).selectFirst("title")?.text() ?: "卷首"
            rows.add(BookChapter(bookUrl = book.bookUrl, title = title, url = "0:$href"))
        }
        when (val source = mobiBook) {
            is KF6Book -> if (source.sectionIdMap[0] == null) {
                source.sections.firstOrNull()?.let { preface(it.href, source.getSectionText(it)) }
            }
            is KF8Book -> if (source.sectionIdMap[0] == null) {
                source.sections.firstOrNull { it.href.isNotEmpty() }?.let { preface(it.href, source.getSectionText(it)) }
            }
        }
        val stack = ArrayDeque<TOC>()
        stack.addAll(mobiBook.toc.orEmpty().asReversed())
        while (stack.isNotEmpty()) {
            val ref = stack.removeLast()
            rows.add(BookChapter(bookUrl = book.bookUrl, title = ref.label, url = "${rows.size}:${ref.href}",
                isVolume = ref.subitems != null))
            stack.addAll(ref.subitems.orEmpty().asReversed())
        }
        return linkDocument(rows, mobi = true)
    }

    override fun getContent(chapter: BookChapter): String? {
        return when (val book = mobiBook) {
            is KF8Book -> getContentKF8(book, chapter)
            is KF6Book -> getContentKF6(book, chapter)
            else -> error("impossible condition")
        }
    }

    private fun getContentKF6(kf6Book: KF6Book, chapter: BookChapter): String? {
        if (chapter.isVolume && chapter.url.startsWith("skip:")) return ""
        var section = kf6Book.getSectionByHref(chapter.url) ?: return null
        val nextSectionHref = chapter.getVariable("nextUrl")

        val sb = StringBuilder()
        sb.append(kf6Book.getSectionText(section))
        while (true) {
            section = section.next ?: break
            if (section.href == nextSectionHref.substringAfter(":")) {
                break
            }
            if (kf6Book.sectionIdMap[section.index] != null) {
                break
            }
            sb.append(kf6Book.getSectionText(section))
        }

        val soup = Jsoup.parse(sb.toString())

        soup.select("title").remove()
        soup.select("[style*=display:none]").remove()
        soup.select("img[recindex]").forEach {
            val recindex = it.attr("recindex")
            it.clearAttributes()
            it.attr("src", "recindex:$recindex")
        }

        return format(soup.outerHtml())
    }

    private fun getContentKF8(kf8Book: KF8Book, chapter: BookChapter): String? {
        if (chapter.isVolume && chapter.url.startsWith("skip:")) return ""
        var section = kf8Book.getSectionByHref(chapter.url) ?: return null
        val nextSectionHref = chapter.getVariable("nextUrl")
        val nextPos = kf8Book.parsePosURI(nextSectionHref)

        val sb = StringBuilder()
        sb.append(kf8Book.getTextByHref(chapter.url, nextSectionHref))
        while (true) {
            if (nextPos != null && section.frags.any { it.index == nextPos.fid }) {
                break
            }
            section = section.next ?: break
            if (!section.linear) {
                continue
            }
            if (section.href == nextSectionHref.substringAfter(":")) {
                break
            }
            if (kf8Book.sectionIdMap[section.index] != null) {
                break
            }
            sb.append(kf8Book.getSectionText(section))
        }

        val soup = Jsoup.parse(sb.toString())

        soup.select("title").remove()
        soup.select("[style*=display:none]").remove()

        return format(soup.outerHtml())
    }

    private fun format(html: String): String {
        return HtmlFormatter.formatKeepImg(html)
            .replace(xmlDeclarationRegex, "")
            .replace(doctypeDeclarationRegex, "")
    }

    override fun getImage(href: String): InputStream? = when (val source = mobiBook) {
        is KF6Book -> source.getResourceByHref(href)?.inputStream()
        is KF8Book -> source.getResourceByHref(href)?.inputStream()
        else -> null
    }

    override fun upBookInfo() {
        writeJpeg { mobiBook.getCover()?.let { BitmapFactory.decodeByteArray(it, 0, it.size) } }
        val metadata = mobiBook.metadata
        book.name = metadata.title
        if (book.name.isEmpty()) {
            book.name = book.originName.replace("(?i)\\.(mobi|azw3)$".toRegex(), "")
        }
        if (metadata.author.isNotEmpty()) {
            book.author = metadata.author.first()
        }
        if (metadata.description.isNotBlank()) {
            book.intro = HtmlFormatter.format(metadata.description)
        }
    }
}
