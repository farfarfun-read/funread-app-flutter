package com.farfarfun.funread.data

import android.content.Context
import android.database.Cursor
import android.util.Log
import androidx.sqlite.db.SimpleSQLiteQuery
import androidx.sqlite.db.SupportSQLiteDatabase
import androidx.sqlite.db.SupportSQLiteOpenHelper
import androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory
import com.farfarfun.funread.data.dao.*
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import org.json.JSONObject
import splitties.init.appCtx
import java.util.Locale
import java.util.concurrent.Callable

val appDb by lazy { AppDatabase(appCtx, AppDatabase.DATABASE_NAME, true) }

private val catalog by lazy {
    JSONObject(checkNotNull(NativeCore.appJson(NativeCore.DATABASE_OPEN, byteArrayOf())).decodeToString())
}

private class StoreCallback(private val defaults: Boolean) :
    SupportSQLiteOpenHelper.Callback(catalog.getInt("version")) {

    private fun SupportSQLiteDatabase.applyStatements(key: String) {
        val statements = catalog.getJSONArray(key)
        for (i in 0 until statements.length()) execSQL(statements.getString(i))
    }

    override fun onConfigure(db: SupportSQLiteDatabase) {
        db.setForeignKeyConstraintsEnabled(true)
        if (db.version != 0 && db.version != version) {
            error("Unsupported migration from ${db.version} to $version")
        }
    }

    override fun onUpgrade(db: SupportSQLiteDatabase, oldVersion: Int, newVersion: Int) {
        error("Unsupported migration from $oldVersion to $newVersion")
    }

    override fun onCorruption(db: SupportSQLiteDatabase) {
        error("Database failed its integrity check")
    }

    override fun onCreate(db: SupportSQLiteDatabase) {
        check(!db.query("SELECT 1 FROM sqlite_master WHERE type='table' AND name NOT IN ('android_metadata','sqlite_sequence') LIMIT 1")
            .use { it.moveToFirst() }) { "Refusing to initialize a non-empty database" }
        if (defaults) {
            try {
                db.setLocale(Locale.CHINESE)
            } catch (e: Exception) {
                Log.e("AppDatabase", "设置数据库区域失败", e)
            }
        }
        db.applyStatements("create")
    }

    override fun onOpen(db: SupportSQLiteDatabase) {
        val identity = db.query("SELECT identity_hash FROM room_master_table WHERE id=42").use {
            if (it.moveToFirst()) it.getString(0) else null
        }
        check(identity == catalog.getString("identity")) { "Database schema mismatch" }
        db.beginTransaction()
        try {
            if (defaults) {
                db.applyStatements("open")
                if (!db.query("SELECT 1 FROM keyboardAssists LIMIT 1").use { it.moveToFirst() }) {
                    for (entry in DefaultData.keyboardAssists) {
                        db.execSQL(catalog.getJSONObject("queries").getString("keyboardAssists.insert"),
                            arrayOf<Any>(entry.type, entry.key, entry.value, entry.serialNo))
                    }
                }
            }
            db.applyStatements("tracking")
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }
}

class AppDatabase(context: Context, name: String, defaults: Boolean) : AutoCloseable {
    companion object {
        const val DATABASE_NAME = "funread.db"
        const val BOOK_TABLE_NAME = "books"
        const val BOOK_SOURCE_TABLE_NAME = "book_sources"
        const val RSS_SOURCE_TABLE_NAME = "rssSources"
    }

    val openHelper: SupportSQLiteOpenHelper = FrameworkSQLiteOpenHelperFactory().create(
        SupportSQLiteOpenHelper.Configuration.builder(context).name(name).callback(StoreCallback(defaults)).build()
    ).apply { setWriteAheadLoggingEnabled(true) }
    private val db get() = openHelper.writableDatabase
    private val queries = catalog.getJSONObject("queries")
    private val revisions = MutableStateFlow(emptyMap<String, Long>())

    override fun close() = openHelper.close()

    fun runInTransaction(action: Runnable) = transaction { action.run() }
    fun <T> runInTransaction(action: Callable<T>): T = transaction { action.call() }

    private inline fun <T> transaction(block: () -> T): T {
        val connection = db
        val outer = !connection.inTransaction()
        connection.beginTransactionNonExclusive()
        val dirty = mutableListOf<String>()
        val result: T
        try {
            result = block()
            if (outer) {
                connection.query("SELECT name FROM changed_tables").use {
                    while (it.moveToNext()) dirty.add(it.getString(0))
                }
                if (dirty.isNotEmpty()) connection.execSQL("DELETE FROM changed_tables")
            }
            connection.setTransactionSuccessful()
        } finally {
            connection.endTransaction()
        }
        if (dirty.isNotEmpty()) revisions.update { old ->
            old.toMutableMap().apply { for (table in dirty) this[table] = (old[table] ?: 0L) + 1L }
        }
        return result
    }

    internal fun changes(vararg tables: String, emitInitialState: Boolean = true) =
        revisions.map { current -> tables.map { current[it] } }.distinctUntilChanged()
            .drop(if (emitInitialState) 0 else 1)

    internal fun <T> observe(vararg tables: String, read: () -> T): Flow<T> =
        changes(*tables).map { read() }.flowOn(IO)

    private fun query(key: String, args: Array<out Any?>): Cursor {
        val sql = queries.getString(key)
        val statement = if ("?*" in sql) {
            val count = args.size - sql.count { it == '?' } + 1
            sql.replace("?*", List(count) { "?" }.joinToString(","))
        } else sql
        return db.query(statement, args)
    }

    internal fun <T> rows(key: String, vararg args: Any?, read: Row.() -> T): List<T> =
        query(key, args).use { cursor ->
            val row = Row(cursor)
            buildList { while (cursor.moveToNext()) add(row.read()) }
        }

    internal fun <T> first(key: String, vararg args: Any?, read: Row.() -> T): T? =
        query(key, args).use { cursor -> if (cursor.moveToFirst()) Row(cursor).read() else null }

    internal fun nullableLong(key: String, vararg args: Any?): Long? = query(key, args).use {
        if (it.moveToFirst() && !it.isNull(0)) it.getLong(0) else null
    }

    internal fun text(key: String, vararg args: Any?): String? = query(key, args).use {
        if (it.moveToFirst()) it.getString(0) else null
    }

    internal fun nullableInt(key: String, vararg args: Any?) = nullableLong(key, *args)?.toInt()
    internal fun long(key: String, vararg args: Any?) = nullableLong(key, *args) ?: 0L
    internal fun int(key: String, vararg args: Any?) = long(key, *args).toInt()
    internal fun boolean(key: String, vararg args: Any?) = int(key, *args) != 0

    internal fun execute(key: String, vararg args: Any?): Int = transaction {
        db.compileStatement(queries.getString(key)).use { statement ->
            SimpleSQLiteQuery.bind(statement, args)
            statement.executeUpdateDelete()
        }
    }

    internal fun <T> batch(key: String, rows: Array<out T>, bind: (T) -> Array<Any?>): List<Long> {
        if (rows.isEmpty()) return emptyList()
        val sql = queries.getString(key)
        val insert = sql.startsWith("INSERT")
        return transaction {
            db.compileStatement(sql).use { statement ->
                rows.map { row ->
                    statement.clearBindings()
                    SimpleSQLiteQuery.bind(statement, bind(row))
                    if (insert) statement.executeInsert() else statement.executeUpdateDelete().toLong()
                }
            }
        }
    }

    val bookDao: BookDao = object : BookDao { override val database = this@AppDatabase }
    val bookGroupDao: BookGroupDao = object : BookGroupDao { override val database = this@AppDatabase }
    val bookSourceDao: BookSourceDao = object : BookSourceDao { override val database = this@AppDatabase }
    val bookChapterDao: BookChapterDao = object : BookChapterDao { override val database = this@AppDatabase }
    val replaceRuleDao: ReplaceRuleDao = object : ReplaceRuleDao { override val database = this@AppDatabase }
    val searchBookDao: SearchBookDao = object : SearchBookDao { override val database = this@AppDatabase }
    val searchKeywordDao: SearchKeywordDao = object : SearchKeywordDao { override val database = this@AppDatabase }
    val rssSourceDao: RssSourceDao = object : RssSourceDao { override val database = this@AppDatabase }
    val bookmarkDao: BookmarkDao = object : BookmarkDao { override val database = this@AppDatabase }
    val rssArticleDao: RssArticleDao = object : RssArticleDao { override val database = this@AppDatabase }
    val rssStarDao: RssStarDao = object : RssStarDao { override val database = this@AppDatabase }
    val rssReadRecordDao: RssReadRecordDao = object : RssReadRecordDao { override val database = this@AppDatabase }
    val cookieDao: CookieDao = object : CookieDao { override val database = this@AppDatabase }
    val txtTocRuleDao: TxtTocRuleDao = object : TxtTocRuleDao { override val database = this@AppDatabase }
    val readRecordDao: ReadRecordDao = object : ReadRecordDao { override val database = this@AppDatabase }
    val httpTTSDao: HttpTTSDao = object : HttpTTSDao { override val database = this@AppDatabase }
    val cacheDao: CacheDao = object : CacheDao { override val database = this@AppDatabase }
    val ruleSubDao: RuleSubDao = object : RuleSubDao { override val database = this@AppDatabase }
    val dictRuleDao: DictRuleDao = object : DictRuleDao { override val database = this@AppDatabase }
    val keyboardAssistsDao: KeyboardAssistsDao = object : KeyboardAssistsDao { override val database = this@AppDatabase }
    val serverDao: ServerDao = object : ServerDao { override val database = this@AppDatabase }
}
