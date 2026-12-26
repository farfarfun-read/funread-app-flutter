package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

// Rules, including JS and paginated requests, keep the original Book reference.
// Defer putVariable itself: even a short value can delete an existing large-value file.
internal class ContentVariables(val owner: Book, val allowRename: Boolean, source: BookSource) {
    // Take the revision before fetching the first page. A deleted source must not become a preview.
    private val revision = source.copy(ruleContent = source.ruleContent?.copy())
    private val persisted = appDb.bookSourceDao.has(revision.bookSourceUrl)

    fun currentSource(): Boolean {
        val current = editedBookSource(revision.bookSourceUrl) ?: return !persisted
        return current.sameContentSource(revision)
    }

    val original = owner.copy()
    val changes = mutableMapOf<String, String?>()
    val conflicts = mutableSetOf<String>()

    @Synchronized
    fun put(key: String, value: String?): Boolean {
        changes[key] = value
        return true
    }

    @Synchronized
    fun get(key: String) = if (key in changes) changes[key].orEmpty() else original.getVariable(key)
}

private val active = ThreadLocal<ContentVariables?>()
private val pending = mutableSetOf<ContentVariables>()

internal fun Book.contentVariables() = active.get()?.takeIf { it.owner === this }

// Called by both shelf edits and chapter requests under the SQLite write transaction.
// A changed file-backed key may have no JSON entry before or after a write.
internal fun Book.markVariableChanges(keys: Collection<String>) {
    synchronized(pending) {
        for (request in pending) {
            if (request.original.bookUrl == bookUrl) request.conflicts.addAll(keys)
        }
    }
}

internal suspend fun withContentVariables(
    source: BookSource, book: Book, chapter: BookChapter, allowRename: Boolean = true, load: suspend () -> String
): String {
    if (source.bookSourceUrl != book.origin || chapter.bookUrl != book.bookUrl ||
        !appDb.bookDao.has(book.bookUrl)) return load()
    val index = chapter.index
    val url = chapter.url
    val initialTitle = chapter.title
    val request = ContentVariables(book, allowRename, source)
    synchronized(pending) { pending.add(request) }
    try {
        val result = try {
            withContext(active.asContextElement(request)) { load() }
        } catch (error: Throwable) {
            if (chapter.title != initialTitle) {
                chapter.title = initialTitle
                chapter.titleMD5 = null
            }
            throw error
        }
        val context = currentCoroutineContext()
        context.ensureActive()
        if (request.changes.isEmpty()) return result
        appDb.runInTransaction {
            context.ensureActive()
            val before = request.original
            val current = editedBook(before.bookUrl) ?: return@runInTransaction
            if (!request.currentSource() || !current.sameSourceBook(before) || !book.sameSourceBook(before) ||
                source.bookSourceUrl != before.origin || chapter.bookUrl != before.bookUrl ||
                chapter.index != index || chapter.url != url ||
                readerChapter(before.bookUrl, index)?.let { it.url == url && it.title == chapter.title } != true
            ) return@runInTransaction
            val accepted = request.changes.filterKeys { key ->
                key !in request.conflicts && current.variableMap[key] == before.variableMap[key]
            }
            for ((key, value) in accepted) current.putVariable(key, value)
            if (accepted.isNotEmpty()) {
                appDb.bookDao.setBookVariables(current.bookUrl, current.variable)
                current.markVariableChanges(accepted.keys)
            }
            book.publishVariables(current)
        }
        return result
    } finally {
        synchronized(pending) { pending.remove(request) }
    }
}
