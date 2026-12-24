package com.farfarfun.funread.model

import com.farfarfun.funread.api.ProgressAction
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.actionFor
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.book.update
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.utils.toastOnUi
import java.text.DecimalFormat

internal fun readingProgress(
    chapter: Int, total: Int, page: Int, count: Int, format: DecimalFormat
): String {
    if (total == 0 || count == 0 && chapter == 0) return "0.0%"
    val ratio = when {
        NativeCore.available -> NativeCore.readingRatio(chapter, total, page, count)
        count == 0 -> (chapter + 1.0f) / total.toDouble()
        else -> chapter * 1.0f / total + 1.0f / total * (page + 1) / count.toDouble()
    }
    val label = format.format(ratio)
    return if (count != 0 && label == "100.0%" && (chapter + 1 != total || page + 1 != count)) {
        "99.9%"
    } else label
}

internal enum class ProgressTarget { UNCHANGED, POSITION, CHAPTER }

internal fun BookProgress.target(index: Int, pos: Int, chapters: Int): ProgressTarget {
    if (NativeCore.available) {
        return ProgressTarget.entries[NativeCore.progressTarget(durChapterIndex, durChapterPos, index, pos, chapters)]
    }
    return when {
        durChapterIndex >= chapters -> ProgressTarget.UNCHANGED
        durChapterIndex != index -> ProgressTarget.CHAPTER
        durChapterPos != pos -> ProgressTarget.POSITION
        else -> ProgressTarget.UNCHANGED
    }
}

internal fun syncReaderProgress(
    book: Book?,
    newProgressAction: ((BookProgress) -> Unit)?,
    uploadSuccessAction: (() -> Unit)?,
    syncSuccessAction: (() -> Unit)?
) {
    if (!AppConfig.syncBookProgress || book == null) return
    Coroutine.async {
        AppWebDav.getBookProgress(book)
    }.onError {
        AppLog.put("拉取阅读进度失败", it)
    }.onSuccess { progress ->
        when (progress.actionFor(book, ProgressMode.SYNC)) {
            ProgressAction.UPLOAD -> Coroutine.async {
                AppWebDav.uploadBookProgress(BookProgress(book), uploadSuccessAction)
                book.update()
            }
            ProgressAction.NOTIFY -> newProgressAction?.invoke(checkNotNull(progress))
            ProgressAction.EQUAL -> syncSuccessAction?.invoke()
            else -> Unit
        }
    }
}

internal fun BaseViewModel.loadReaderProgress(
    book: Book,
    alertSync: ((BookProgress) -> Unit)?,
    applyProgress: (BookProgress) -> Unit,
    message: String
) {
    if (!AppConfig.syncBookProgress) return
    execute {
        AppWebDav.getBookProgress(book)
    }.onError {
        AppLog.put("拉取阅读进度失败《${book.name}》\n${it.localizedMessage}", it)
    }.onSuccess { progress ->
        progress ?: return@onSuccess
        when (progress.actionFor(book, ProgressMode.OPEN, book.simulatedTotalChapterNum())) {
            ProgressAction.PROMPT -> alertSync?.invoke(progress)
            ProgressAction.APPLY -> {
                applyProgress(progress)
                AppLog.put("自动同步阅读进度成功《${book.name}》 ${progress.durChapterTitle}")
                context.toastOnUi(message)
            }
            else -> Unit
        }
    }
}
