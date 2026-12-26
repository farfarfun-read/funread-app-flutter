package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isImage

// A URL can be reused in several chapters. Index alone is also insufficient after a TOC refresh.
internal class AudioTrack(book: Book, chapter: BookChapter, val url: String) {
    private val bookUrl = book.bookUrl
    private val origin = book.origin
    private val index = chapter.index
    private val chapterUrl = chapter.url

    fun matches(book: Book?, chapter: BookChapter?, position: Int, playUrl: String) =
        book != null && book.isAudio && book.bookUrl == bookUrl && book.origin == origin &&
            chapter != null && chapter.bookUrl == bookUrl && chapter.index == index &&
            chapter.url == chapterUrl && index == position && url == playUrl
}

internal fun BookSource?.sameContentSource(other: BookSource?): Boolean {
    if (this == null || other == null) return this === other
    return bookSourceUrl == other.bookSourceUrl && bookSourceType == other.bookSourceType &&
        lastUpdateTime == other.lastUpdateTime && getContentRule() == other.getContentRule() &&
        header == other.header && jsLib == other.jsLib && loginCheckJs == other.loginCheckJs &&
        enabledCookieJar == other.enabledCookieJar
}

internal fun currentMediaChapter(book: Book, source: BookSource?, chapter: BookChapter): Boolean {
    if (book.bookUrl != chapter.bookUrl || source != null && book.origin != source.bookSourceUrl) return false
    val stored = editedBook(book.bookUrl) ?: return false
    return stored.isAudio == book.isAudio && stored.isImage == book.isImage && stored.sameSourceBook(book) &&
        readerChapter(book.bookUrl, chapter.index)?.url == chapter.url &&
        (source == null || editedBookSource(book.origin).sameContentSource(source))
}
