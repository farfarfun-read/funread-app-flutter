package com.farfarfun.funread

import android.content.ContentValues
import android.database.sqlite.SQLiteConstraintException
import android.database.sqlite.SQLiteDatabase
import androidx.room.Room
import androidx.sqlite.db.SupportSQLiteDatabase
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.AppDatabase
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class RoomParityTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val tables = listOf(
        "books", "book_groups", "book_sources", "chapters", "replace_rules", "searchBooks",
        "search_keywords", "cookies", "rssSources", "bookmarks", "rssArticles", "rssReadRecords",
        "rssStars", "txtTocRules", "readRecord", "httpTTS", "caches", "ruleSubs", "dictRules",
        "keyboardAssists", "servers"
    )

    private fun fixture(db: SupportSQLiteDatabase, table: String, row: Int): ContentValues {
        val values = ContentValues()
        db.query("pragma table_info([$table])").use { cursor ->
            while (cursor.moveToNext()) {
                val column = cursor.getString(1)
                val key = "[$column]"
                val required = cursor.getInt(3) == 1 || cursor.getInt(5) > 0
                when {
                    !required && row == 1 -> values.putNull(key)
                    cursor.getString(2) == "TEXT" -> {
                        val field = if (table == "searchBooks" && column == "origin") "bookSourceUrl" else column
                        values.put(key, "$field-$row 雪😀'\n")
                    }
                    cursor.getString(2) == "INTEGER" -> values.put(key, if (row == 1) 1L else 4294967298L)
                    else -> error("Unexpected column type in $table.$column")
                }
            }
        }
        return values
    }

    private fun snapshot(name: String, seed: Boolean) = buildString {
        val room = Room.databaseBuilder(context, AppDatabase::class.java, name).build()
        try {
            val db = room.openHelper.writableDatabase
            assertEquals(75, db.version)
            fun report(sql: String) {
                db.query(sql).use { cursor ->
                    appendLine(sql)
                    appendLine(cursor.columnNames.contentToString())
                    while (cursor.moveToNext()) {
                        appendLine((0 until cursor.columnCount).joinToString("|") { i ->
                            if (cursor.isNull(i)) "null" else "${cursor.getType(i)}:${cursor.getString(i)}"
                        })
                    }
                }
            }
            fun count(table: String) = db.query("select count(*) from [$table]").use {
                check(it.moveToFirst())
                it.getInt(0)
            }
            report("select type,name,sql from sqlite_master where type in ('table','view','index') order by type,name")
            report("select * from room_master_table order by id")
            for (table in tables) {
                if (seed) {
                    for (row in 1..2) db.insert("[$table]", SQLiteDatabase.CONFLICT_ABORT, fixture(db, table, row))
                }
                assertEquals(table, 2, count(table))
                report("pragma table_info([$table])")
                report("pragma foreign_key_list([$table])")
                report("pragma index_list([$table])")
                report("select * from [$table] order by rowid")
                try {
                    db.insert("[$table]", SQLiteDatabase.CONFLICT_ABORT, fixture(db, table, 1))
                    error("Duplicate accepted in $table")
                } catch (_: SQLiteConstraintException) {
                    assertEquals(table, 2, count(table))
                }
            }
            report("select * from book_sources_part order by bookSourceUrl")
            assertEquals(2, count("book_sources_part"))
            db.query("pragma foreign_key_check").use { check(!it.moveToFirst()) }
            db.beginTransaction()
            try {
                db.execSQL("delete from books")
                assertEquals(0, count("chapters"))
                assertEquals(2, count("searchBooks"))
                db.execSQL("delete from book_sources")
                assertEquals(0, count("searchBooks"))
                assertEquals(0, count("book_sources_part"))
            } finally {
                db.endTransaction()
            }
            for (table in tables) assertEquals(table, 2, count(table))
        } finally {
            room.close()
        }
    }

    @Test
    fun reopenAndCompare() {
        val phase = InstrumentationRegistry.getArguments().getString("roomPhase")
        assumeTrue(phase == "original" || phase == "upgrade")
        val report = snapshot("fixture-75.db", phase == "original")
        File(context.filesDir, "room-$phase.txt").writeText(report)
        if (phase == "upgrade") {
            val fresh = snapshot("fixture-new.db", true)
            File(context.filesDir, "room-fresh.txt").writeText(fresh)
            assertEquals(fresh, report)
        }
    }
}
