package com.farfarfun.funread.api

import android.content.Context
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule.Companion.setChapter
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule.Companion.setCoroutineContext
import com.farfarfun.funread.utils.DocumentUtils
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.isTrue
import java.io.File
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal sealed interface ChapterPurchase {
    class Website(val url: String) : ChapterPurchase
    data object Refresh : ChapterPurchase
    data object Unchanged : ChapterPurchase
}

// The confirmation and the script must refer to the same book, chapter, and source rules.
internal suspend fun confirmedPurchase(
    book: Book, chapter: BookChapter, source: BookSource,
    evaluate: suspend (String) -> String = { script ->
        val rule = AnalyzeRule(book, source)
        rule.setCoroutineContext(currentCoroutineContext())
        rule.setBaseUrl(chapter.url)
        rule.setChapter(chapter)
        rule.evalJS(script).toString()
    }
): ChapterPurchase {
    check(!book.isLocal && book.origin == source.bookSourceUrl && book.bookUrl == chapter.bookUrl)
    val draft = ChapterEdit(book, chapter)
    draft.current()
    check(editedBookSource(book.origin).sameContentSource(source)) { "书源已变更，请重新确认" }
    val script = source.getContentRule().payAction
    check(!script.isNullOrBlank()) { "没有章节购买规则" }
    currentCoroutineContext().ensureActive()
    val result = evaluate(script)
    currentCoroutineContext().ensureActive()
    draft.current()
    check(editedBookSource(book.origin).sameContentSource(source)) { "书源已变更，请检查购买结果" }
    return when {
        result.isAbsUrl() -> ChapterPurchase.Website(result)
        result.isTrue() -> {
            draft.refresh(false)
            ChapterPurchase.Refresh
        }
        else -> ChapterPurchase.Unchanged
    }
}

internal fun refreshReaderImage(book: Book, src: String) {
    check(editedBook(book.bookUrl)?.sameSourceBook(book) == true) { "书籍已变更" }
    val image = BookHelp.getImage(book, src)
    ImageProvider.bitmapLruCache.remove(image.absolutePath)
    check(!image.exists() || image.delete()) { "无法清除图片缓存" }
}

internal fun saveReaderImage(context: Context, book: Book, src: String, folder: Uri) {
    val image = BookHelp.getImage(book, src)
    check(image.isFile && image.length() > 0) { "未找到图片缓存" }
    image.inputStream().use { input ->
        if (folder.isContentScheme()) {
            val dir = checkNotNull(DocumentFile.fromTreeUri(context, folder)) { "无法访问图片目录" }
            val target = checkNotNull(DocumentUtils.createFileIfNotExist(dir, image.name)) { "无法创建图片文件" }
            checkNotNull(context.contentResolver.openOutputStream(target.uri, "wt")) { "无法写入图片" }
                .use { input.copyTo(it) }
        } else {
            val dir = File(folder.path ?: folder.toString())
            val target = FileUtils.createFileIfNotExist(dir, image.name)
            if (target.canonicalFile != image.canonicalFile) target.outputStream().use { input.copyTo(it) }
        }
    }
}
