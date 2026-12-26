package com.farfarfun.funread.model

import com.farfarfun.funread.api.ProgressAction
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.actionFor
import com.farfarfun.funread.api.sameSourceBook
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineStart
import java.util.concurrent.atomic.AtomicLong

internal enum class ProgressTarget { UNCHANGED, POSITION, CHAPTER }

private val textRequests = AtomicLong()
private val mangaRequests = AtomicLong()

internal class ReaderProgressRequest(private val owner: Book) {
    val snapshot = owner.copy()
    private val sequence = when {
        ReadBook.book === owner -> textRequests
        ReadManga.book === owner -> mangaRequests
        else -> null
    }
    private val id = sequence?.incrementAndGet()
    private val web = ReadBook.webBookProgress
    private val index = if (sequence === textRequests) ReadBook.durChapterIndex else ReadManga.durChapterIndex
    private val position = if (sequence === textRequests) ReadBook.durChapterPos else ReadManga.durChapterPos

    fun current(): Boolean {
        if (sequence == null || sequence.get() != id || !owner.sameSourceBook(snapshot)) return false
        fun currentPosition(readerIndex: Int, readerPos: Int) = NativeCore.progressCurrent(
            owner.durChapterIndex, owner.durChapterPos, snapshot.durChapterIndex, snapshot.durChapterPos,
            readerIndex, readerPos, index, position
        )
        return if (sequence === textRequests) {
            ReadBook.book === owner && ReadBook.webBookProgress === web &&
                currentPosition(ReadBook.durChapterIndex, ReadBook.durChapterPos)
        } else {
            ReadManga.book === owner && currentPosition(ReadManga.durChapterIndex, ReadManga.durChapterPos)
        }
    }
}

internal fun syncReaderProgress(
    book: Book?,
    newProgressAction: ((BookProgress) -> Unit)?,
    uploadSuccessAction: (() -> Unit)?,
    syncSuccessAction: (() -> Unit)?
) {
    if (!AppConfig.syncBookProgress || book == null) return
    val request = ReaderProgressRequest(book)
    if (!request.current()) return
    Coroutine.async(start = CoroutineStart.LAZY) {
        AppWebDav.getBookProgress(request.snapshot)
    }.onError {
        if (request.current()) AppLog.put("拉取阅读进度失败", it)
    }.onSuccess { progress ->
        if (!request.current() || !AppConfig.syncBookProgress) return@onSuccess
        when (progress.actionFor(request.snapshot, ProgressMode.SYNC)) {
            ProgressAction.UPLOAD -> Coroutine.async {
                val local = BookProgress(book)
                if (!request.current()) return@async
                AppWebDav.uploadBookProgress(local) {
                    if (request.current() && AppConfig.syncBookProgress) uploadSuccessAction?.invoke()
                }
            }
            ProgressAction.NOTIFY -> newProgressAction?.invoke(checkNotNull(progress))
            ProgressAction.EQUAL -> syncSuccessAction?.invoke()
            else -> Unit
        }
    }.start()
}

internal fun BaseViewModel.loadReaderProgress(
    book: Book,
    alertSync: ((BookProgress) -> Unit)?,
    applyProgress: (BookProgress) -> Unit,
    message: String
) {
    if (!AppConfig.syncBookProgress) return
    val request = ReaderProgressRequest(book)
    if (!request.current()) return
    executeLazy {
        AppWebDav.getBookProgress(request.snapshot)
    }.onError {
        if (request.current()) AppLog.put("拉取阅读进度失败《${book.name}》\n${it.localizedMessage}", it)
    }.onSuccess { progress ->
        if (progress == null || !request.current() || !AppConfig.syncBookProgress) return@onSuccess
        when (progress.actionFor(book, ProgressMode.OPEN, book.simulatedTotalChapterNum())) {
            ProgressAction.PROMPT -> alertSync?.invoke(progress)
            ProgressAction.APPLY -> {
                applyProgress(progress)
                AppLog.put("自动同步阅读进度成功《${book.name}》 ${progress.durChapterTitle}")
                context.toastOnUi(message)
            }
            else -> Unit
        }
    }.start()
}
