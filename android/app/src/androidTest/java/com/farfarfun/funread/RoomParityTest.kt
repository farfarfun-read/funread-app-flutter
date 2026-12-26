package com.farfarfun.funread

import android.content.ContentValues
import android.database.sqlite.SQLiteConstraintException
import android.database.sqlite.SQLiteDatabase
import androidx.room.RoomDatabase
import androidx.room.Room
import androidx.sqlite.db.SupportSQLiteDatabase
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.AppDatabase
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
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

    private fun text(field: String, row: Int) = "$field-$row 雪😀'\n"

    private fun fixture(db: SupportSQLiteDatabase, table: String, row: Int): ContentValues {
        val values = ContentValues()
        db.query("pragma table_info([$table])").use { cursor ->
            while (cursor.moveToNext()) {
                val column = cursor.getString(1)
                val key = "[$column]"
                val required = cursor.getInt(3) == 1 || cursor.getInt(5) > 0
                when {
                    !required && row == 1 && column != "bookSourceGroup" -> values.putNull(key)
                    cursor.getString(2) == "TEXT" -> {
                        values.put(key, when ("$table.$column") {
                            "servers.type" -> "WEBDAV"
                            "books.readConfig" -> """{"reverseToc":true}"""
                            "book_sources.ruleSearch" -> """{"bookList":"@CSS:li"}"""
                            "book_sources.bookSourceGroup" -> "test"
                            "searchBooks.origin" -> text("bookSourceUrl", row)
                            "searchBooks.name", "searchBooks.author" -> column
                            "chapters.bookUrl" -> text("bookUrl", 1)
                            "rssArticles.origin", "rssArticles.sort" -> column
                            "rssReadRecords.record" -> text("link", row)
                            else -> text(column, row)
                        })
                    }
                    table == "book_sources" && column == "enabled" -> values.put(key, 1)
                    cursor.getString(2) == "INTEGER" -> values.put(key, if (row == 1) 1L else 4294967298L)
                    else -> error("Unexpected column type in $table.$column")
                }
            }
        }
        return values
    }

    private fun daoRows(room: AppDatabase) = runBlocking {
        val rows = linkedMapOf(
            "books" to room.bookDao.flowAll().first().map { it.bookUrl to it.readConfig?.reverseToc },
            "book_groups" to room.bookGroupDao.all.map { it.groupName },
            "book_sources" to room.bookSourceDao.all.map { it.bookSourceUrl to it.ruleSearch?.bookList },
            "chapters" to room.bookChapterDao.getChapterList(text("bookUrl", 1)).map { it.url },
            "replace_rules" to room.replaceRuleDao.all.map { it.name },
            "searchBooks" to room.searchBookDao.changeSourceByGroup("name", "author", "").map { it.bookUrl },
            "search_keywords" to room.searchKeywordDao.flowByUsage().first().map { it.word },
            "cookies" to (1..2).map { checkNotNull(room.cookieDao.get(text("url", it))).cookie },
            "rssSources" to room.rssSourceDao.all.map { it.sourceName },
            "bookmarks" to room.bookmarkDao.all.map { it.time },
            "rssArticles" to room.rssArticleDao.flowByOriginSort("origin", "sort").first().map { it.link to it.read },
            "rssReadRecords" to room.rssReadRecordDao.getRecords().map { it.record },
            "rssStars" to room.rssStarDao.all.map { it.link },
            "txtTocRules" to room.txtTocRuleDao.all.map { it.name },
            "readRecord" to room.readRecordDao.allShow.map { it.bookName to it.readTime },
            "httpTTS" to room.httpTTSDao.all.map { it.name },
            "caches" to (1..2).map { checkNotNull(room.cacheDao.get(text("key", it))).value },
            "ruleSubs" to room.ruleSubDao.all.map { it.name },
            "dictRules" to room.dictRuleDao.all.map { it.name },
            "keyboardAssists" to room.keyboardAssistsDao.all.map { it.key },
            "servers" to room.serverDao.all.map { it.name to it.type }
        )
        assertEquals(tables, rows.keys.toList())
        for ((table, values) in rows) assertEquals(table, 2, values.distinct().size)
        assertEquals(text("word", 2), rows.getValue("search_keywords").first())
        assertEquals(text("url", 1), rows.getValue("chapters").first())
        assertEquals(text("bookUrl", 2) to true, rows.getValue("books").first())
        assertEquals(text("bookSourceUrl", 2) to "@CSS:li", rows.getValue("book_sources").last())
        assertEquals(text("value", 2), room.cacheDao.get(text("key", 2), 4294967297L))
        assertEquals(null, room.cacheDao.get(text("key", 2), 4294967298L))
        rows.entries.joinToString("\n")
    }

    private fun snapshot(name: String, seed: Boolean) = buildString {
        val room = if (InstrumentationRegistry.getArguments().getString("roomPhase") == "original") {
            val reference = AppDatabase::class.java.asSubclass(RoomDatabase::class.java)
            checkNotNull(AppDatabase::class.java.cast(Room.databaseBuilder(context, reference, name).build()))
        } else AppDatabase(context, name, false)
        try {
            val position = room.inspectFile(name) { db ->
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
                        for (row in 2 downTo 1) db.insert("[$table]", SQLiteDatabase.CONFLICT_ABORT, fixture(db, table, row))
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
                val daoPosition = length
                for (statement in listOf(
                    "update books set name = 'same', author = 'same'",
                    "update chapters set [index] = 1",
                    "update chapters set bookUrl = 'missing'",
                    "update searchBooks set origin = 'missing'"
                )) {
                    try {
                        db.execSQL(statement)
                        error("Constraint not enforced for $statement")
                    } catch (_: SQLiteConstraintException) {
                        appendLine("Rejected $statement")
                    }
                }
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
                daoPosition
            }
            insert(position, daoRows(room) + "\n")
        } finally {
            room.close()
        }
    }

    @Test
    fun reopenAndCompare() {
        val phase = InstrumentationRegistry.getArguments().getString("roomPhase")
        assumeTrue(phase == "original" || phase == "upgrade")
        val fresh = if (phase == "upgrade") {
            verifyStore(context)
            snapshot("fixture-new.db", true).also {
                File(context.filesDir, "room-fresh.txt").writeText(it)
            }
        } else null
        val report = snapshot("fixture-75.db", phase == "original")
        File(context.filesDir, "room-$phase.txt").writeText(report)
        if (fresh != null) assertEquals(fresh, report)
    }
}
