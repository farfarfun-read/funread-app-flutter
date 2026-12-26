package com.farfarfun.funread.model.localBook

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import me.ag2s.umdlib.umd.UmdReader

class UmdFile(book: Book) : ParsedDocument(book) {
    companion object : BaseLocalBookParse(::UmdFile)

    private val umdBook = LocalBook.getBookInputStream(book).use { input ->
        checkNotNull(UmdReader().read(input)) { "无法读取 UMD 书籍" }.also(::installUmdDecoder)
    }

    override fun upBookInfo() {
        writeCover { output -> umdBook.cover.coverData?.let { output.write(it) } }
        val header = umdBook.header
        book.name = header.title
        book.author = header.author
        book.kind = header.bookType
    }

    override fun getContent(chapter: BookChapter): String {
        val index = chapter.url.toIntOrNull() ?: chapter.index
        require(index in umdBook.chapters.contentLengths.indices) { "UMD 章节已变更" }
        return umdBook.chapters.getContentString(index)
    }

    override fun getChapterList(): ArrayList<BookChapter> {
        val chapters = umdBook.chapters
        val offsets = chapters.contentLengths.toIntArray()
        require(validUmdDirectory(offsets, chapters.titles.size, chapters.contents.size(), chapters.totalContentLen)) {
            "UMD 章节范围无效"
        }
        return chapters.titles.indices.mapTo(ArrayList()) { index ->
            BookChapter(title = chapters.getTitle(index), index = index, bookUrl = book.bookUrl, url = index.toString())
        }
    }
}
