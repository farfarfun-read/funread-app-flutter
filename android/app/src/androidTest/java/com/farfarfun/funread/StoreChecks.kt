package com.farfarfun.funread

import android.content.Context
import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.ReadRecord
import androidx.room.RoomDatabase
import androidx.sqlite.db.SupportSQLiteDatabase
import androidx.sqlite.db.SupportSQLiteOpenHelper
import androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals

// Never have two SQLite runtimes holding locks on the same database file.
internal fun <T> AppDatabase.inspectFile(
    name: String = AppDatabase.DATABASE_NAME,
    inspect: (SupportSQLiteDatabase) -> T
): T = synchronized(this) {
    if (RoomDatabase::class.java.isInstance(this)) {
        val original = checkNotNull(RoomDatabase::class.java.cast(this))
        return@synchronized inspect(original.openHelper.writableDatabase)
    }
    open()
    close()
    val callback = object : SupportSQLiteOpenHelper.Callback(75) {
        override fun onConfigure(db: SupportSQLiteDatabase) { db.setForeignKeyConstraintsEnabled(true) }
        override fun onCreate(db: SupportSQLiteDatabase) = error("Missing fixture database")
        override fun onUpgrade(db: SupportSQLiteDatabase, oldVersion: Int, newVersion: Int) =
            error("Unexpected schema $oldVersion")
        override fun onCorruption(db: SupportSQLiteDatabase) = error("Corrupt fixture")
    }
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val config = SupportSQLiteOpenHelper.Configuration.builder(context).name(name).callback(callback).build()
    FrameworkSQLiteOpenHelperFactory().create(config).use { helper ->
        helper.setWriteAheadLoggingEnabled(true)
        inspect(helper.writableDatabase)
    }
}

internal fun verifyStore(context: Context) {
    val name = "fixture-transactions.db"
    context.deleteDatabase(name)
    try {
        AppDatabase(context, name, false).use { store ->
            store.validate()
            val titles = listOf("甲", "乙", "一", "三", "雪😀", "Zebra", "Äpfel", "Book")
            store.readRecordDao.insert(*titles.map { ReadRecord("phone", it, 4294967298L) }.toTypedArray())
            val expected = store.inspectFile(name) { db ->
                db.query("SELECT bookName FROM readRecord ORDER BY bookName COLLATE LOCALIZED").use {
                    buildList { while (it.moveToNext()) add(it.getString(0)) }
                }
            }
            assertEquals(titles.size, expected.size)
            assertEquals(expected, store.readRecordDao.allShow.map { it.bookName })
            assertEquals(titles.size * 4294967298L, store.readRecordDao.allTime)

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
