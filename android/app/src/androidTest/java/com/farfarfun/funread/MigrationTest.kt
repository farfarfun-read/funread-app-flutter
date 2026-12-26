package com.farfarfun.funread

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import androidx.room.RoomDatabase
import androidx.room.Room
import androidx.room.testing.MigrationTestHelper
import androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.AppDatabase
import androidx.room.migration.Migration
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

    private val original = InstrumentationRegistry.getArguments().getString("roomPhase") == "original"

    // Load historical migrations only from the unmodified v1.3.1 fixture.
    @Suppress("UNCHECKED_CAST")
    private val reference by lazy {
        val type = Class.forName("com.farfarfun.funread.data.DatabaseMigrations")
        type.getMethod("getMigrations").invoke(type.getField("INSTANCE").get(null)) as Array<Migration>
    }

    @get:Rule
    val helper = MigrationTestHelper(
        InstrumentationRegistry.getInstrumentation(),
        checkNotNull(AppDatabase::class.java.canonicalName),
        FrameworkSQLiteOpenHelperFactory()
    )

    private fun prepare(seed: Int, version: Int) {
        context.deleteDatabase(name)
        val fixture = File(context.filesDir, "migration-$seed-$version.db")
        if (seed != version && !original) {
            fixture.copyTo(context.getDatabasePath(name))
            return
        }
        helper.createDatabase(name, seed).use { db ->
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
            for (from in seed until version) {
                reference.single { it.startVersion == from && it.endVersion == from + 1 }
                    .migrate(db)
                db.version = from + 1
            }
        }
        if (seed != version) context.getDatabasePath(name).copyTo(fixture, overwrite = true)
    }

    private fun snapshot(version: Int): List<String> {
        val path = context.getDatabasePath(name).path
        return SQLiteDatabase.openDatabase(path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
            assertEquals(version, db.version)
            db.rawQuery("pragma integrity_check", null).use {
                check(it.moveToFirst())
                assertEquals("ok", it.getString(0))
            }
            db.rawQuery("select name, author, durChapterIndex, durChapterPos, durChapterTime from books where bookUrl=?",
                arrayOf(url)).use {
                check(it.moveToFirst())
                assertEquals("迁移😀", it.getString(0))
                assertEquals("Fixture", it.getString(1))
                assertEquals(3, it.getInt(2))
                assertEquals(205, it.getInt(3))
                assertEquals(4294967298L, it.getLong(4))
            }
            db.rawQuery("select sql from sqlite_master where sql is not null order by type,name", null).use {
                buildList { while (it.moveToNext()) add(it.getString(0)) }
            }
        }
    }

    // The exported schemas at these versions differ from databases built by the previous migrations.
    private val exportErrors = mapOf(
        16 to "migration",
        26 to "duplicate column name: singleUrl",
        30 to "no such column: androidId",
        31 to "no such table: epubChapters",
        35 to "duplicate column name: loginUi"
    )

    private fun migrate(version: Int, seed: Int): String {
        prepare(seed, version)
        val unsupported = !original && version < 75
        val expected = when {
            unsupported -> "migration"
            version == seed -> exportErrors[version]
            else -> null
        }
        val before = if (expected != null) snapshot(version) else null
        val room = if (original) {
            val type = AppDatabase::class.java.asSubclass(RoomDatabase::class.java)
            val builder = Room.databaseBuilder(context, type, name)
                .fallbackToDestructiveMigrationFrom(false, 1, 2, 3, 4, 5, 6, 7, 8, 9)
                .addMigrations(*reference)
            checkNotNull(AppDatabase::class.java.cast(builder.build()))
        } else AppDatabase(context, name, false)
        try {
            try {
                room.inspectFile(name) { db ->
                    assertEquals(75, db.version)
                    db.query("pragma foreign_key_check").use { check(!it.moveToFirst()) }
                }
            } catch (error: RuntimeException) {
                val matches = if (unsupported || version == 16) error is IllegalStateException else error is SQLiteException
                if (!matches || expected == null || !error.message.orEmpty().contains(expected, true)) throw error
                assertEquals(before, snapshot(version))
                if (unsupported) return "unsupported, schema and progress retained"
                return "failed as in v1.3.1 ($expected), schema and progress retained"
            }
            check(expected == null) { "Expected rejection of schema $version" }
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
        val errors = mutableListOf<String>()
        val historical = listOf(25 to 26, 29 to 30, 29 to 31, 34 to 35)
        report.bufferedWriter().use { output ->
            for ((seed, version) in (1..75).map { it to it } + historical) {
                val path = if (seed == version) "$version" else "$seed->$version"
                val result = try {
                    migrate(version, seed)
                } catch (failure: Throwable) {
                    errors.add(path)
                    failure.stackTraceToString()
                }
                output.appendLine("$path $result")
                output.flush()
            }
        }
        check(errors.isEmpty()) { "Migration failures for schema versions $errors" }
    }
}
