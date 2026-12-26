package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.ui.book.import.local.ImportBook
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.mapParallel
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.consumeAsFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.withContext

// Mutations and collection run on the main dispatcher. Sort a stable snapshot off-thread.
internal class ImportRows<T>(private val order: (List<T>, String?) -> List<T>) {
    private class Page<T>(val rows: List<T>, val query: String?)
    private val page = MutableStateFlow(Page<T>(emptyList(), null))
    val rows get() = page.value.rows

    val data = flow {
        page.collect { before ->
            val sorted = withContext(IO) { order(before.rows, before.query) }
            if (before === page.value) emit(sorted)
        }
    }

    fun replace(items: List<T>) {
        page.value = Page(items.toList(), page.value.query)
    }

    fun filter(query: String? = page.value.query) {
        page.value = Page(rows, query)
    }
}

internal suspend fun importShelfNames(): Set<String> {
    val books = appDb.bookDao.flowLocal().first()
    return buildSet {
        for (book in books) {
            add(book.originName)
            if (book.isArchive) add(book.archiveName)
        }
    }
}

internal fun importFolder(root: FileDoc, recursive: Boolean) = flow {
    require(root.isDir)
    val shelf = importShelfNames()
    val base = root.asFile()?.canonicalPath
    val seen = hashSetOf<String>()
    val folders = Channel<FileDoc>(Channel.UNLIMITED)
    var remaining = 0
    fun schedule(doc: FileDoc) {
        val key = doc.asFile()?.canonicalPath ?: doc.uri.toString()
        if (base != null && key != base && !key.startsWith(base.trimEnd('/') + "/")) return
        if (seen.add(key)) {
            remaining++
            folders.trySend(doc).getOrThrow()
        }
    }
    schedule(root)
    try {
        folders.consumeAsFlow().mapParallel(16) { folder ->
            checkNotNull(folder.list { item ->
                !item.name.startsWith(".") && (item.isDir || fileKind(item.name) != FileKind.UNKNOWN)
            })
        }.takeWhile { entries ->
            currentCoroutineContext().ensureActive()
            remaining--
            val rows = ArrayList<ImportBook>()
            for (entry in entries) {
                if (recursive && entry.isDir) schedule(entry)
                else rows.add(ImportBook(entry, !entry.isDir && entry.name in shelf))
            }
            if (rows.isNotEmpty()) emit(rows)
            remaining > 0
        }.collect {}
    } finally {
        folders.cancel()
    }
}.flowOn(IO)
