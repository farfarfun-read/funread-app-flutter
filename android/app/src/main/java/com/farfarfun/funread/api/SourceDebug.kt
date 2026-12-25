package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.contentSample
import com.farfarfun.funread.help.book.isWebFile
import com.farfarfun.funread.help.source.sortUrls
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.debugTarget
import com.farfarfun.funread.model.rss.Rss
import com.farfarfun.funread.model.rssDebugStep
import com.farfarfun.funread.model.webBook.WebBook

internal suspend fun debugFeed(source: RssSource, output: Debug.Callback) =
    Debug.session(source.sourceUrl, output) {
        val url = source.sourceUrl
        Debug.log(url, "︾开始解析")
        val sort = source.sortUrls().first()
        val articles = Rss.getArticlesAwait(sort.first, sort.second, source, 1).first
        val content = source.ruleContent
        val step = rssDebugStep(articles.isEmpty(), !source.ruleArticles.isNullOrBlank(),
            !source.ruleDescription.isNullOrBlank(), !content.isNullOrEmpty())
        when (step) {
            0 -> Debug.log(url, "⇒列表页解析成功，为空")
            1 -> Debug.log(url, "⇒存在描述规则，不解析内容页")
            else -> {
                Debug.log(url, "︽列表页解析完成")
                Debug.log(url, showTime = false)
                if (step == 2) {
                    Debug.log(url, "⇒内容规则为空，默认获取整个网页", state = 1000)
                } else {
                    Debug.log(url, "︾开始解析内容页")
                    Debug.log(url, Rss.getContentAwait(articles.first(), checkNotNull(content), source))
                    Debug.log(url, "︽内容页解析完成", state = 1000)
                }
                return@session
            }
        }
        Debug.log(url, "︽解析完成", state = 1000)
    }

internal suspend fun debugBook(source: BookSource, key: String, output: Debug.Callback) =
    Debug.session(source.bookSourceUrl, output) {
        val url = source.bookSourceUrl
        val target = debugTarget(key)
        val book = when (target) {
            1 -> {
                Debug.log(url, "⇒开始访问详情页:$key")
                Book(origin = url, bookUrl = key)
            }
            3 -> {
                Debug.log(url, "⇒开始访目录页:${key.substring(2)}")
                Book(origin = url, tocUrl = key.substring(2))
            }
            4 -> {
                Debug.log(url, "⇒开始访正文页:${key.substring(2)}")
                content(source, Book(origin = url), BookChapter(title = "调试", url = key.substring(2)), null)
                return@session
            }
            else -> {
                val label = if (target == 2) "发现" else "搜索"
                val books = if (target == 2) {
                    val address = key.substringAfter("::")
                    Debug.log(url, "⇒开始访问发现页:$address")
                    Debug.log(url, "︾开始解析发现页")
                    WebBook.exploreBookAwait(source, address)
                } else {
                    Debug.log(url, "⇒开始搜索关键字:$key")
                    Debug.log(url, "︾开始解析搜索页")
                    WebBook.searchBookAwait(source, key)
                }
                if (books.isEmpty()) {
                    Debug.log(url, "︽未获取到书籍", state = -1)
                    return@session
                }
                Debug.log(url, "︽${label}页解析完成")
                Debug.log(url, showTime = false)
                books.first().toBook()
            }
        }
        if (target != 3) {
            if (book.tocUrl.isNotBlank()) {
                Debug.log(url, "≡已获取目录链接,跳过详情页")
                Debug.log(url, showTime = false)
            } else {
                Debug.log(url, "︾开始解析详情页")
                WebBook.getBookInfoAwait(source, book)
                Debug.log(url, "︽详情页解析完成")
                Debug.log(url, showTime = false)
                if (book.isWebFile) {
                    Debug.log(url, "≡文件类书源跳过解析目录", state = 1000)
                    return@session
                }
            }
        }
        Debug.log(url, "︾开始解析目录页")
        val chapters = WebBook.getChapterListAwait(source, book).getOrThrow().contentSample()
        Debug.log(url, "︽目录页解析完成")
        Debug.log(url, showTime = false)
        if (chapters.isEmpty()) {
            Debug.log(url, "≡没有正文章节", state = 1000)
            return@session
        }
        content(source, book, chapters.first(), chapters.last().url)
    }

private suspend fun content(source: BookSource, book: Book, chapter: BookChapter, next: String?) {
    Debug.log(source.bookSourceUrl, "︾开始解析正文页")
    WebBook.getContentAwait(source, book, chapter, next, needSave = false)
    Debug.log(source.bookSourceUrl, "︽正文页解析完成", state = 1000)
}
