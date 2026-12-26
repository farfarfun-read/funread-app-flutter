package com.farfarfun.funread

import android.content.Context
import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import org.junit.Assert.assertEquals

internal fun verifyStore(context: Context) {
    val name = "fixture-transactions.db"
    context.deleteDatabase(name)
    try {
        AppDatabase(context, name, false).use { store ->
            val db = store.openHelper.writableDatabase
            val queries = JSONObject(checkNotNull(NativeCore.appJson(NativeCore.DATABASE_OPEN, byteArrayOf()))
                .decodeToString()).getJSONObject("queries")
            for (key in queries.keys()) {
                val sql = queries.getString(key).replace("?*", "?,?")
                try {
                    db.query("EXPLAIN $sql").use { check(it.moveToFirst()) }
                } catch (e: Exception) {
                    throw AssertionError("Could not prepare $key", e)
                }
            }

            val url = "file://transaction/雪😀"
            val book = Book(bookUrl = url, name = "A ',?%雪", author = "Test", durChapterPos = 205)
            val chapter = BookChapter(bookUrl = url, url = "1", title = "Start")
            store.runInTransaction {
                store.bookDao.insert(book)
                store.bookChapterDao.insert(chapter)
            }
            assertEquals(url, store.bookDao.findByName("absent", book.name).single().bookUrl)
            check(store.bookDao.findByName().isEmpty())
            val before = runBlocking { store.changes("books", "chapters").take(1).toList().single() }
            val rolledBack = runCatching {
                store.runInTransaction(Runnable {
                    store.bookDao.delete(book)
                    assertEquals(0, store.bookChapterDao.getChapterCount(url))
                    error("rollback fixture")
                })
            }
            check(rolledBack.exceptionOrNull()?.message == "rollback fixture")
            assertEquals(205, store.bookDao.getBook(url)?.durChapterPos)
            assertEquals(1, store.bookChapterDao.getChapterCount(url))
            runBlocking {
                withTimeout(5000) {
                    val states = mutableListOf<List<Long?>>()
                    val watch = launch(start = CoroutineStart.UNDISPATCHED) {
                        store.changes("books", "chapters").take(2).toList(states)
                    }
                    assertEquals(before, states.single())
                    store.runInTransaction {
                        store.bookDao.upProgress(url, 206)
                        store.bookDao.delete(book)
                    }
                    watch.join()
                    assertEquals(before.map { checkNotNull(it) + 1 }, states.last())
                    assertEquals(0, store.bookChapterDao.getChapterCount(url))
                }
            }
        }
    } finally {
        context.deleteDatabase(name)
    }
}
