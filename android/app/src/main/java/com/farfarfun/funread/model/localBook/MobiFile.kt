package com.farfarfun.funread.model.localBook

import android.graphics.BitmapFactory
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.utils.HtmlFormatter
import org.jsoup.Jsoup
import java.io.InputStream

class MobiFile(book: Book) : NativeDocument(book, "MOBI") {
    companion object : BaseLocalBookParse(::MobiFile) {
        private val xmlDeclarationRegex = "<\\?xml[^>]*>".toRegex()
        private val doctypeDeclarationRegex = "<!DOCTYPE[^>]*>".toRegex()
    }

    private val metadata get() = info.getJSONObject("metadata")

    override fun getChapterList(): ArrayList<BookChapter> {
        val rows = arrayListOf<BookChapter>()
        if (!info.isNull("preface")) {
            val preface = info.getJSONObject("preface")
            val href = preface.getString("href")
            val html = checkNotNull(resource("section/" + preface.getInt("index")))
            val title = Jsoup.parse(html.decodeToString()).selectFirst("title")?.text() ?: "卷首"
            rows.add(BookChapter(bookUrl = book.bookUrl, title = title, url = "0:$href"))
        }
        val toc = info.getJSONArray("toc")
        for (i in 0 until toc.length()) {
            val entry = toc.getJSONObject(i)
            rows.add(BookChapter(bookUrl = book.bookUrl, title = entry.getString("label"),
                url = "${rows.size}:${entry.getString("href")}", isVolume = entry.getBoolean("volume")))
        }
        return linkDocument(rows, mobi = true)
    }

    override fun getContent(chapter: BookChapter): String? {
        if (chapter.isVolume && chapter.url.startsWith("skip:")) return ""
        val next = chapter.getVariable("nextUrl")
        val html = resource("chapter/${chapter.url}\n$next") ?: return null
        val soup = Jsoup.parse(html.decodeToString())
        soup.select("title, [style*=display:none]").remove()
        if (!metadata.getBoolean("kf8")) {
            soup.select("img[recindex]").forEach {
                val recindex = it.attr("recindex")
                it.clearAttributes()
                it.attr("src", "recindex:$recindex")
            }
        }
        return format(soup.outerHtml())
    }

    private fun format(html: String): String {
        return HtmlFormatter.formatKeepImg(html)
            .replace(xmlDeclarationRegex, "")
            .replace(doctypeDeclarationRegex, "")
    }

    override fun getImage(href: String): InputStream? = resource("image/$href")?.inputStream()

    override fun upBookInfo() {
        writeJpeg { resource("cover")?.let { BitmapFactory.decodeByteArray(it, 0, it.size) } }
        book.name = metadata.getString("title")
        if (book.name.isEmpty()) {
            book.name = book.originName.replace("(?i)\\.(mobi|azw3)$".toRegex(), "")
        }
        val authors = metadata.getJSONArray("author")
        if (authors.length() > 0) book.author = authors.getString(0)
        val description = metadata.getString("description")
        if (description.isNotBlank()) book.intro = HtmlFormatter.format(description)
    }
}
