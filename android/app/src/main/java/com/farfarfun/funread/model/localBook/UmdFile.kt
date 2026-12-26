package com.farfarfun.funread.model.localBook

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter

class UmdFile(book: Book) : NativeDocument(book, epub = false) {
    companion object : BaseLocalBookParse(::UmdFile)

    override fun upBookInfo() {
        writeCover { output -> resource("cover.jpeg")?.let { output.write(it) } }
        book.name = info.getString("title")
        book.author = info.getString("author")
        book.kind = info.getString("kind")
    }

    override fun getContent(chapter: BookChapter): String {
        val index = chapter.url.toIntOrNull() ?: chapter.index
        return checkNotNull(resource(index.toString())) { "UMD 章节已变更" }.decodeToString()
    }

    override fun getChapterList(): ArrayList<BookChapter> {
        val titles = info.getJSONArray("titles")
        return (0 until titles.length()).mapTo(ArrayList()) { index ->
            BookChapter(title = titles.getString(index), index = index, bookUrl = book.bookUrl, url = index.toString())
        }
    }
}
