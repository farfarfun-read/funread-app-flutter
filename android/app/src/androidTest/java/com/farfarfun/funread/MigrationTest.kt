package com.farfarfun.funread

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import androidx.room.Room
import androidx.room.testing.MigrationTestHelper
import androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.DatabaseMigrations
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class MigrationTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val name = "migration-test"
    private val url = "https://migration.invalid/雪😀"

    @get:Rule
    val helper = MigrationTestHelper(
        InstrumentationRegistry.getInstrumentation(),
        AppDatabase::class.java.canonicalName,
        FrameworkSQLiteOpenHelperFactory()
    )

    private fun prepare(version: Int) {
        context.deleteDatabase(name)
        helper.createDatabase(name, version).use { db ->
            val book = ContentValues()
            db.query("pragma table_info(books)").use { cursor ->
                while (cursor.moveToNext()) {
                    if (cursor.getInt(3) == 0) continue
                    val key = "[${cursor.getString(1)}]"
                    if (cursor.getString(2) == "TEXT") book.put(key, key) else book.put(key, 0)
                }
            }
            book.put("[bookUrl]", url)
            book.put("[name]", "迁移😀")
            book.put("[author]", "Fixture")
            book.put("[type]", 1)
            book.put("[durChapterIndex]", 3)
            book.put("[durChapterPos]", 205)
            book.put("[durChapterTime]", 4294967298L)
            db.insert("books", SQLiteDatabase.CONFLICT_ABORT, book)
        }
    }

    private fun migrate(version: Int): String {
        prepare(version)
        val room = Room.databaseBuilder(context, AppDatabase::class.java, name)
            .fallbackToDestructiveMigrationFrom(false, 1, 2, 3, 4, 5, 6, 7, 8, 9)
            .addMigrations(*DatabaseMigrations.migrations)
            .build()
        try {
            val db = try {
                room.openHelper.writableDatabase
            } catch (error: IllegalStateException) {
                if (version != 16 || !error.message.orEmpty().contains("migration", true)) throw error
                SQLiteDatabase.openDatabase(context.getDatabasePath(name).path, null, SQLiteDatabase.OPEN_READONLY).use { old ->
                    assertEquals(version, old.version)
                    old.rawQuery("select durChapterPos from books where bookUrl=?", arrayOf(url)).use {
                        check(it.moveToFirst())
                        assertEquals(205, it.getInt(0))
                    }
                }
                return "missing migration, original progress retained"
            }
            assertEquals(75, db.version)
            db.query("pragma foreign_key_check").use { check(!it.moveToFirst()) }
            val book = room.bookDao.getBook(url)
            if (version < 10) {
                check(book == null)
                return "destructive migration"
            }
            checkNotNull(book)
            assertEquals("迁移😀", book.name)
            assertEquals("Fixture", book.author)
            assertEquals(3, book.durChapterIndex)
            assertEquals(205, book.durChapterPos)
            assertEquals(4294967298L, book.durChapterTime)
            return "75 ${book.type} ${book.name} ${book.durChapterIndex} ${book.durChapterPos} ${book.durChapterTime}"
        } finally {
            room.close()
        }
    }

    @Test
    fun migrateAll() {
        val report = File(context.filesDir, "migrations.txt")
        val errors = mutableListOf<Int>()
        report.bufferedWriter().use { output ->
            for (version in 1..74) {
                val result = try {
                    migrate(version)
                } catch (failure: Throwable) {
                    errors.add(version)
                    failure.stackTraceToString()
                }
                output.appendLine("$version $result")
                output.flush()
            }
        }
        check(errors.isEmpty()) { "Migration failures for schema versions $errors" }
    }
}
