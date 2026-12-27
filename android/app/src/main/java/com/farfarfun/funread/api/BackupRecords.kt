package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppConst.androidId
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.data.entities.KeyboardAssist
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.RssStar
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.upType
import com.farfarfun.funread.help.storage.BackupAES
import com.farfarfun.funread.help.storage.BackupPolicy
import com.farfarfun.funread.help.storage.ImportOldData
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.GSONStrict
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.writeToOutputStream
import kotlinx.coroutines.ensureActive
import java.io.File
import java.util.concurrent.Callable
import kotlin.coroutines.CoroutineContext

internal class BackupRecords(private val dir: File, private val context: CoroutineContext) {
    private fun write(name: String, rows: List<*>) {
        context.ensureActive()
        if (rows.isNotEmpty()) File(dir, name).outputStream().buffered().use {
            GSON.writeToOutputStream(it, rows)
        }
    }

    fun save(aes: BackupAES) {
        val servers = appDb.runInTransaction(Callable {
            write("bookshelf.json", appDb.bookDao.all)
            write("bookmark.json", appDb.bookmarkDao.all)
            write("bookGroup.json", appDb.bookGroupDao.all)
            write("bookSource.json", appDb.bookSourceDao.all)
            write("rssSources.json", appDb.rssSourceDao.all)
            write("rssStar.json", appDb.rssStarDao.all)
            context.ensureActive()
            val rules = appDb.replacementJson()
            if (!rules.contentEquals("[]".encodeToByteArray())) File(dir, "replaceRule.json").writeBytes(rules)
            write("readRecord.json", appDb.readRecordDao.all)
            write("searchHistory.json", appDb.searchKeywordDao.all)
            write("sourceSub.json", appDb.ruleSubDao.all)
            write("txtTocRule.json", appDb.txtTocRuleDao.all)
            write("httpTTS.json", appDb.httpTTSDao.all)
            write("keyboardAssists.json", appDb.keyboardAssistsDao.all)
            write("dictRule.json", appDb.dictRuleDao.all)
            GSON.toJson(appDb.serverDao.all)
        })
        File(dir, "servers.json").writeText(aes.encryptBase64(servers))
    }

    private inline fun <reified T> rows(name: String): List<T> {
        context.ensureActive()
        val file = File(dir, name)
        if (!file.isFile) return emptyList()
        return file.inputStream().buffered().use { GSONStrict.fromJsonArray<T>(it).getOrThrow() }
    }

    private fun sources(): List<BookSource> {
        val file = File(dir, "bookSource.json")
        if (!file.isFile) return emptyList()
        val json = file.readText()
        val result = GSONStrict.fromJsonArray<BookSource>(json)
        val sources = result.getOrElse {
            if (!json.contains("\"ruleSearchUrl\"") && !json.contains("\"ruleBookUrlPattern\"")) throw it
            ImportOldData.fromOldBookSources(json)
        }
        require(sources.all { it.bookSourceUrl.isNotBlank() }) { "书源地址为空" }
        return sources
    }

    fun restore(aes: BackupAES, policy: BackupPolicy) {
        val servers = File(dir, "servers.json").takeIf { it.isFile }?.readText()?.let { text ->
            val json = if (text.trimStart().startsWith("[")) text else aes.decryptStr(text)
            GSONStrict.fromJsonArray<Server>(json).getOrThrow()
        }
        appDb.runInTransaction {
            val books = appDb.bookDao
            for (book in rows<Book>("bookshelf.json")) {
                context.ensureActive()
                require(book.bookUrl.isNotBlank()) { "书籍地址为空" }
                book.upType()
                if (book.isLocal) {
                    if (policy.ignoreLocalBook) continue
                    book.coverUrl = LocalBook.getCoverPath(book)
                }
                if (books.has(book.bookUrl)) books.update(book) else {
                    // REPLACE on the unique (name, author) index would also delete chapters.
                    check(!books.has(book.name, book.author)) { "书架已存在同名书籍《${book.name}》" }
                    books.insert(book)
                }
            }
            appDb.bookmarkDao.insert(*rows<Bookmark>("bookmark.json").toTypedArray())
            appDb.bookGroupDao.insert(*rows<BookGroup>("bookGroup.json").toTypedArray())
            appDb.bookSourceDao.insert(*sources().toTypedArray())
            appDb.rssSourceDao.insert(*rows<RssSource>("rssSources.json").toTypedArray())
            appDb.rssStarDao.insert(*rows<RssStar>("rssStar.json").toTypedArray())
            appDb.replaceRuleDao.insert(*rows<ReplaceRule>("replaceRule.json").toTypedArray())
            appDb.searchKeywordDao.insert(*rows<SearchKeyword>("searchHistory.json").toTypedArray())
            appDb.ruleSubDao.insert(*rows<RuleSub>("sourceSub.json").toTypedArray())
            appDb.txtTocRuleDao.insert(*rows<TxtTocRule>("txtTocRule.json").toTypedArray())
            appDb.httpTTSDao.insert(*rows<HttpTTS>("httpTTS.json").toTypedArray())
            appDb.dictRuleDao.insert(*rows<DictRule>("dictRule.json").toTypedArray())
            appDb.keyboardAssistsDao.insert(*rows<KeyboardAssist>("keyboardAssists.json").toTypedArray())
            val records = appDb.readRecordDao
            for (record in rows<ReadRecord>("readRecord.json")) {
                val local = if (record.deviceId == androidId)
                    records.getReadTime(record.deviceId, record.bookName) else null
                if (local == null || local < record.readTime) records.insert(record)
            }
            if (servers != null) appDb.serverDao.insert(*servers.toTypedArray())
            context.ensureActive()
        }
        ContentRules.invalidate()
    }
}
