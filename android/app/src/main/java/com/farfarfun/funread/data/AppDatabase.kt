package com.farfarfun.funread.data

import android.util.Log
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.sqlite.db.SupportSQLiteDatabase
import com.farfarfun.funread.data.dao.BookChapterDao
import com.farfarfun.funread.data.dao.BookDao
import com.farfarfun.funread.data.dao.BookGroupDao
import com.farfarfun.funread.data.dao.BookSourceDao
import com.farfarfun.funread.data.dao.BookmarkDao
import com.farfarfun.funread.data.dao.CacheDao
import com.farfarfun.funread.data.dao.CookieDao
import com.farfarfun.funread.data.dao.DictRuleDao
import com.farfarfun.funread.data.dao.HttpTTSDao
import com.farfarfun.funread.data.dao.KeyboardAssistsDao
import com.farfarfun.funread.data.dao.ReadRecordDao
import com.farfarfun.funread.data.dao.ReplaceRuleDao
import com.farfarfun.funread.data.dao.RssArticleDao
import com.farfarfun.funread.data.dao.RssReadRecordDao
import com.farfarfun.funread.data.dao.RssSourceDao
import com.farfarfun.funread.data.dao.RssStarDao
import com.farfarfun.funread.data.dao.RuleSubDao
import com.farfarfun.funread.data.dao.SearchBookDao
import com.farfarfun.funread.data.dao.SearchKeywordDao
import com.farfarfun.funread.data.dao.ServerDao
import com.farfarfun.funread.data.dao.TxtTocRuleDao
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.Cache
import com.farfarfun.funread.data.entities.Cookie
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.data.entities.KeyboardAssist
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.data.entities.RssReadRecord
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.RssStar
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.model.NativeCore
import org.json.JSONArray
import splitties.init.appCtx
import java.util.Locale

val appDb by lazy {
    Room.databaseBuilder(appCtx, AppDatabase::class.java, AppDatabase.DATABASE_NAME)
        // The v1.3.1 database already uses schema 75. Never recreate an unknown schema.
        .allowMainThreadQueries()
        .addCallback(AppDatabase.dbCallback)
        .build()
}

@Database(
    version = 75,
    exportSchema = true,
    entities = [Book::class, BookGroup::class, BookSource::class, BookChapter::class,
        ReplaceRule::class, SearchBook::class, SearchKeyword::class, Cookie::class,
        RssSource::class, Bookmark::class, RssArticle::class, RssReadRecord::class,
        RssStar::class, TxtTocRule::class, ReadRecord::class, HttpTTS::class, Cache::class,
        RuleSub::class, DictRule::class, KeyboardAssist::class, Server::class],
    views = [BookSourcePart::class]
)
abstract class AppDatabase : RoomDatabase() {

    abstract val bookDao: BookDao
    abstract val bookGroupDao: BookGroupDao
    abstract val bookSourceDao: BookSourceDao
    abstract val bookChapterDao: BookChapterDao
    abstract val replaceRuleDao: ReplaceRuleDao
    abstract val searchBookDao: SearchBookDao
    abstract val searchKeywordDao: SearchKeywordDao
    abstract val rssSourceDao: RssSourceDao
    abstract val bookmarkDao: BookmarkDao
    abstract val rssArticleDao: RssArticleDao
    abstract val rssStarDao: RssStarDao
    abstract val rssReadRecordDao: RssReadRecordDao
    abstract val cookieDao: CookieDao
    abstract val txtTocRuleDao: TxtTocRuleDao
    abstract val readRecordDao: ReadRecordDao
    abstract val httpTTSDao: HttpTTSDao
    abstract val cacheDao: CacheDao
    abstract val ruleSubDao: RuleSubDao
    abstract val dictRuleDao: DictRuleDao
    abstract val keyboardAssistsDao: KeyboardAssistsDao
    abstract val serverDao: ServerDao

    companion object {

        const val DATABASE_NAME = "funread.db"

        const val BOOK_TABLE_NAME = "books"
        const val BOOK_SOURCE_TABLE_NAME = "book_sources"
        const val RSS_SOURCE_TABLE_NAME = "rssSources"

        val dbCallback = object : Callback() {

            override fun onCreate(db: SupportSQLiteDatabase) {
                try {
                    db.setLocale(Locale.CHINESE)
                } catch (e: Exception) {
                    Log.e("AppDatabaseCallback", "设置数据库区域失败", e)
                }
            }

            override fun onOpen(db: SupportSQLiteDatabase) {
                val statements = JSONArray(checkNotNull(
                    NativeCore.appJson(NativeCore.DATABASE_OPEN, byteArrayOf())
                ).decodeToString())
                db.beginTransaction()
                try {
                    for (i in 0 until statements.length()) db.execSQL(statements.getString(i))
                    if (!db.query("select 1 from keyboardAssists limit 1").use { it.moveToFirst() }) {
                        for (entry in DefaultData.keyboardAssists) {
                            db.execSQL(
                                "insert or replace into keyboardAssists(type, key, value, serialNo) values(?, ?, ?, ?)",
                                arrayOf<Any>(entry.type, entry.key, entry.value, entry.serialNo)
                            )
                        }
                    }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
            }
        }
    }
}
