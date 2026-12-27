package com.farfarfun.funread.data

import com.farfarfun.funread.appCtx
import android.content.Context
import android.icu.text.Collator
import com.farfarfun.funread.data.dao.*
import android.icu.util.ULocale
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.NativeCore
import com.google.gson.GsonBuilder
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import org.json.JSONArray
import java.time.LocalDate
import java.util.Locale
import java.util.concurrent.Callable

val appDb by lazy { AppDatabase(appCtx, AppDatabase.DATABASE_NAME, true) }

private val json = GsonBuilder().disableHtmlEscaping().create()

internal class BookDetails(val book: Book, val shelved: Boolean)

internal class SearchSources(val selection: String, val rows: List<BookSourcePart>)

internal class ReaderData(
    val book: Book, val source: BookSource?, val count: Int, val index: Int,
    val visible: Int, val position: Int, val chapter: BookChapter?
)

class AppDatabase(context: Context, name: String, private val defaults: Boolean) : AutoCloseable {
    companion object {
        const val DATABASE_NAME = "funread.db"
        const val BOOK_TABLE_NAME = "books"
        const val BOOK_SOURCE_TABLE_NAME = "book_sources"
        const val RSS_SOURCE_TABLE_NAME = "rssSources"
    }

    private val path = context.getDatabasePath(name)
    private var handle = 0L
    private val revisions = MutableStateFlow(emptyMap<String, Long>())

    @Synchronized
    internal fun open() {
        if (handle != 0L) return
        val directory = checkNotNull(path.parentFile)
        check(directory.isDirectory || directory.mkdirs() || directory.isDirectory)
        val locale = Locale.getDefault()
        val collator = Collator.getInstance(locale).apply { strength = Collator.PRIMARY }
        handle = NativeCore.openStore(path.path, defaults, locale.toString(), collator)
        check(handle != 0L)
    }

    @Synchronized
    internal fun readHandle(): Long {
        open()
        return handle
    }

    @Synchronized
    override fun close() {
        if (handle == 0L) return
        NativeCore.store(handle, "close", "", byteArrayOf())
        handle = 0L
    }

    private fun call(action: String, key: String = "", args: Any? = null) =
        JSONArray(request(action, key, args).decodeToString())

    private fun request(action: String, key: String, args: Any?): ByteArray {
        val input = if (args == null) byteArrayOf() else json.toJson(args).encodeToByteArray()
        return synchronized(this) {
            open()
            NativeCore.store(handle, action, key, input)
        }
    }

    internal fun vacuum() { call("vacuum") }
    internal fun validate() { call("validate") }

    fun runInTransaction(action: Runnable) = transaction { action.run() }
    fun <T> runInTransaction(action: Callable<T>): T = transaction { action.call() }

    // Hold the same monitor across nested DAO calls, including exception rollback.
    private inline fun <T> transaction(block: () -> T): T = synchronized(this) {
        call("begin")
        val result = try {
            block()
        } catch (e: Throwable) {
            try {
                call("rollback")
            } catch (rollback: Throwable) {
                e.addSuppressed(rollback)
            }
            throw e
        }
        val dirty = call("commit")
        if (dirty.length() > 0) revisions.update { old ->
            old.toMutableMap().apply {
                for (index in 0 until dirty.length()) {
                    val table = dirty.getString(index)
                    this[table] = (old[table] ?: 0L) + 1L
                }
            }
        }
        result
    }

    internal fun revision(table: String) = revisions.value[table] ?: 0L

    internal fun changes(vararg tables: String, emitInitialState: Boolean = true) =
        revisions.map { current -> tables.map { current[it] } }.distinctUntilChanged()
            .drop(if (emitInitialState) 0 else 1)

    internal fun <T> observe(vararg tables: String, read: () -> T): Flow<T> =
        changes(*tables).map { read() }.flowOn(IO)

    internal fun <T> rows(key: String, vararg args: Any?, read: Row.() -> T) =
        decodeRows(call("rows", key, args), read)

    internal fun <T> sources(page: String, query: String, shortcut: Int, read: Row.() -> T) =
        decodeRows(call("sources", page, arrayOf<Any>(query, shortcut)), read)

    internal fun searchSources(selection: String): SearchSources {
        val result = call("searchSources", selection)
        return SearchSources(result.getString(0), decodeRows(result.getJSONArray(1), Row::readBookSourcePart))
    }

    internal fun sourceGroups(page: String): List<String> {
        val groups = call("groups", page)
        return List(groups.length()) { groups.getString(it) }.sortedWith(Collator.getInstance(ULocale.SIMPLIFIED_CHINESE))
    }

    private fun <T> decodeRows(result: JSONArray, read: Row.() -> T): List<T> {
        val row = Row(result.getJSONArray(0))
        return List(result.length() - 1) { row.decode(result.getJSONArray(it + 1), read) }
    }

    private fun <T> JSONArray.firstRow(read: Row.() -> T): T? =
        optJSONArray(1)?.let { Row(getJSONArray(0)).decode(it, read) }

    internal fun <T> first(key: String, vararg args: Any?, read: Row.() -> T): T? =
        call("first", key, args).firstRow(read)

    internal fun pendingProgress(files: List<Array<Any>>) =
        decodeRows(call("pendingProgress", args = files), Row::readBook)

    internal fun fileOwner(path: String, alias: String?, name: String) =
        call("fileOwner", args = arrayOf(path, alias, name)).firstRow(Row::readBook)

    internal fun bookDetails(name: String, author: String, url: String): BookDetails? {
        val data = call("details", args = arrayOf(name, author, url.ifBlank { "" }))
        if (data.length() == 0) return null
        val row = data.getJSONArray(1)
        return if (data.isNull(0)) BookDetails(checkNotNull(row.firstRow(Row::readSearchBook)).toBook(), false)
        else BookDetails(checkNotNull(row.firstRow(Row::readBook)), data.getBoolean(0))
    }

    internal fun directory(book: Book, withChapters: Boolean = true): Pair<Book, List<BookChapter>> {
        val data = call("directory", if (withChapters) "list" else "check", bindBook(book))
        val current = checkNotNull(data.getJSONArray(0).firstRow(Row::readBook))
        val chapters = if (withChapters) decodeRows(data.getJSONArray(1), Row::readBookChapter) else emptyList()
        return current to chapters
    }

    internal fun audioChapter(url: String, start: Int, limit: Int) =
        checkNotNull(call("audioChapter", args = arrayOf<Any>(url, start, limit)).firstRow(Row::readBookChapter))

    internal fun checkedChapter(book: Book, chapter: BookChapter, required: Boolean = false): BookChapter? {
        val data = call("first", "BookChapter.checked", arrayOf<Any?>(book.bookUrl, book.origin, book.name,
            book.author, book.isLocal, chapter.index, chapter.url, chapter.title, chapter.start, chapter.end))
        val status = data.optJSONArray(1)?.getInt(0)
        if (status == 1 && chapter.bookUrl == book.bookUrl) return data.firstRow(Row::readBookChapter)
        if (!required) return null
        error(when (status) {
            null -> "书籍已变更"
            -1 -> "章节已删除"
            else -> "章节已变更，请重新打开"
        })
    }

    internal fun reader(mode: String, url: String?, active: Int? = null): ReaderData? {
        val today = LocalDate.now()
        val data = call("reader", mode, arrayOf<Any?>(url.orEmpty(), active, intArrayOf(today.year, today.monthValue, today.dayOfMonth)))
        if (data.length() == 0) return null
        return ReaderData(checkNotNull(data.getJSONArray(4).firstRow(Row::readBook)),
            data.optJSONArray(5)?.firstRow(Row::readBookSource), data.getInt(0), data.getInt(1),
            data.getInt(2), data.getInt(3), data.optJSONArray(6)?.firstRow(Row::readBookChapter))
    }

    private fun scalar(key: String, args: Array<out Any?>) =
        call("first", key, args).optJSONArray(1)?.takeUnless { it.isNull(0) }

    internal fun nullableLong(key: String, vararg args: Any?) = scalar(key, args)?.getLong(0)
    internal fun text(key: String, vararg args: Any?) = scalar(key, args)?.getString(0)

    internal fun nullableInt(key: String, vararg args: Any?) = nullableLong(key, *args)?.toInt()
    internal fun long(key: String, vararg args: Any?) = nullableLong(key, *args) ?: 0L
    internal fun int(key: String, vararg args: Any?) = long(key, *args).toInt()
    internal fun boolean(key: String, vararg args: Any?) = int(key, *args) != 0

    internal fun changeBook(key: String, book: Book, vararg args: Any?): Book? =
        changeShelf(key, bindBook(book), args).firstRow(Row::readBook)

    internal fun changeShelf(key: String, vararg args: Any?) = transaction {
        call("shelf", key, args)
    }

    internal fun exportRss(rows: List<RssSource>) =
        decodeRows(changeRules("exportRss", false, rows), Row::readRssSource)

    internal fun replacementJson() = request("allReplacements", "", null)

    internal fun exportReplacements(rows: List<*>) = transaction {
        request("rules", "exportReplacements", arrayOf(rows))
    }

    internal fun changeRules(key: String, vararg args: Any?) = transaction {
        call("rules", key, args)
    }

    internal fun execute(key: String, vararg args: Any?): Int = transaction {
        call("write", key, arrayOf(args)).getInt(0)
    }

    internal fun <T> batch(key: String, rows: Array<out T>, bind: (T) -> Array<Any?>): List<Long> {
        if (rows.isEmpty()) return emptyList()
        return transaction {
            buildList(rows.size) {
                for (start in rows.indices step 256) {
                    val values = List(minOf(256, rows.size - start)) { bind(rows[start + it]) }
                    val result = call("write", key, values)
                    repeat(result.length()) { add(result.getLong(it)) }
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
