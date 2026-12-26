package com.farfarfun.funread.data.dao

import androidx.room.Dao
import androidx.room.Delete
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Transaction
import androidx.room.Update
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.isNotShelf
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

@Dao
interface BookDao {

    @Query("SELECT type FROM books WHERE bookUrl = :url")
    fun currentType(url: String): Int?

    @Query("SELECT `group` FROM books WHERE bookUrl = :url")
    fun currentGroups(url: String): Long?

    @Query("UPDATE books SET canUpdate = :enabled, type = :type WHERE bookUrl = :url")
    fun setUpdates(url: String, enabled: Boolean, type: Int)

    @Query("UPDATE books SET `group` = :groups WHERE bookUrl = :url")
    fun setGroups(url: String, groups: Long)

    @Query("UPDATE books SET `order` = :value WHERE bookUrl = :url")
    fun setOrder(url: String, value: Int)


    @Query("UPDATE books SET customCoverUrl = :cover WHERE bookUrl = :url")
    fun setCover(url: String, cover: String?)

    @Query("UPDATE books SET variable = :value WHERE bookUrl = :url")
    fun setBookVariables(url: String, value: String?)

    @Query("UPDATE books SET durChapterIndex = :chapter, durChapterPos = :pos WHERE bookUrl = :url")
    fun setTocPosition(url: String, chapter: Int, pos: Int)

    @Query("UPDATE books SET `order` = :value, durChapterTime = :time WHERE bookUrl = :url")
    fun setTop(url: String, value: Int, time: Long)

    fun flowByGroup(groupId: Long): Flow<List<Book>> {
        return when (groupId) {
            BookGroup.IdRoot -> flowRoot()
            BookGroup.IdAll -> flowAll()
            BookGroup.IdLocal -> flowLocal()
            BookGroup.IdAudio -> flowAudio()
            BookGroup.IdNetNone -> flowNetNoGroup()
            BookGroup.IdLocalNone -> flowLocalNoGroup()
            BookGroup.IdError -> flowUpdateError()
            else -> flowByUserGroup(groupId)
        }.map { list ->
            list.filterNot { it.isNotShelf }
        }
    }

    @Query(
        """
        select * from books where type & ${BookType.text} > 0
        and type & ${BookType.local} = 0
        and (($GROUP_MASK_SQL) & `group`) = 0
        and (select show from book_groups where groupId = ${BookGroup.IdNetNone}) != 1
        """
    )
    fun flowRoot(): Flow<List<Book>>

    @Query("SELECT * FROM books order by durChapterTime desc")
    fun flowAll(): Flow<List<Book>>

    @Query("SELECT * FROM books WHERE type & ${BookType.audio} > 0")
    fun flowAudio(): Flow<List<Book>>

    @Query("SELECT * FROM books WHERE type & ${BookType.local} > 0")
    fun flowLocal(): Flow<List<Book>>

    @Query(
        """
        select * from books where type & ${BookType.audio} = 0 and type & ${BookType.local} = 0
        and (($GROUP_MASK_SQL) & `group`) = 0
        """
    )
    fun flowNetNoGroup(): Flow<List<Book>>

    @Query(
        """
        select * from books where type & ${BookType.local} > 0
        and (($GROUP_MASK_SQL) & `group`) = 0
        """
    )
    fun flowLocalNoGroup(): Flow<List<Book>>

    @Query("SELECT * FROM books WHERE (`group` & :group) != 0")
    fun flowByUserGroup(group: Long): Flow<List<Book>>

    @Query("SELECT * FROM books WHERE name like '%'||:key||'%' or author like '%'||:key||'%'")
    fun flowSearch(key: String): Flow<List<Book>>

    @Query("SELECT * FROM books where type & ${BookType.updateError} > 0 order by durChapterTime desc")
    fun flowUpdateError(): Flow<List<Book>>

    @Query("SELECT * FROM books WHERE (`group` & :group) != 0")
    fun getBooksByGroup(group: Long): List<Book>

    @Query("SELECT * FROM books WHERE `name` in (:names)")
    fun findByName(vararg names: String): List<Book>

    @Query("select * from books where originName = :fileName")
    fun getBookByFileName(fileName: String): Book?

    @Query("""SELECT * FROM books WHERE originName = :fileName AND ((type & ${BookType.local}) != 0 OR
        (type = 0 AND (origin = '${BookType.localTag}' OR origin GLOB '${BookType.webDavTag}*'))) LIMIT 2""")
    fun localFileCandidates(fileName: String): List<Book>

    @Query("SELECT * FROM books WHERE (type & ${BookType.archive}) != 0")
    fun archiveFiles(): List<Book>

    @Query("SELECT * FROM books WHERE bookUrl = :bookUrl")
    fun getBook(bookUrl: String): Book?

    @Query("SELECT * FROM books WHERE name = :name and author = :author")
    fun getBook(name: String, author: String): Book?

    @Query("""select distinct bs.* from books, book_sources bs 
        where origin == bookSourceUrl and origin not like '${BookType.localTag}%' 
        and origin not like '${BookType.webDavTag}%'""")
    fun getAllUseBookSource(): List<BookSource>

    @Query("SELECT * FROM books WHERE name = :name and origin = :origin")
    fun getBookByOrigin(name: String, origin: String): Book?

    @get:Query(
        "select count(bookUrl) from books where (($GROUP_MASK_SQL) & `group`) = 0"
    )
    val noGroupSize: Int

    @get:Query("SELECT * FROM books where type & ${BookType.local} = 0")
    val webBooks: List<Book>

    @get:Query("SELECT * FROM books where type & ${BookType.local} = 0 and canUpdate = 1")
    val hasUpdateBooks: List<Book>

    @get:Query("SELECT * FROM books")
    val all: List<Book>

    @Query("SELECT * FROM books where type & :type > 0 and type & ${BookType.local} = 0")
    fun getByTypeOnLine(type: Int): List<Book>

    @get:Query("SELECT * FROM books where type & ${BookType.text} > 0 ORDER BY durChapterTime DESC limit 1")
    val lastReadBook: Book?

    @get:Query("SELECT bookUrl FROM books")
    val allBookUrls: List<String>

    @get:Query("SELECT COUNT(*) FROM books")
    val allBookCount: Int

    @get:Query("select min(`order`) from books")
    val minOrder: Int

    @get:Query("select max(`order`) from books")
    val maxOrder: Int

    @Query("select exists(select 1 from books where bookUrl = :bookUrl)")
    fun has(bookUrl: String): Boolean

    @Query("select exists(select 1 from books where name = :name and author = :author)")
    fun has(name: String, author: String): Boolean

    @Query(
        """select exists(select 1 from books where type & ${BookType.local} > 0 
        and (originName = :fileName or (origin != '${BookType.localTag}' and origin like '%' || :fileName)))"""
    )
    fun hasFile(fileName: String): Boolean

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg book: Book)

    @Update
    fun update(vararg book: Book)

    @Delete
    fun delete(vararg book: Book)

    @Transaction
    fun replace(oldBook: Book, newBook: Book) {
        delete(oldBook)
        insert(newBook)
    }

    @Query("""UPDATE books SET lastCheckCount = 0, durChapterTime = :time,
        durChapterIndex = :chapter, durChapterPos = :pos,
        durChapterTitle = COALESCE(:title, durChapterTitle)
        WHERE bookUrl = :url AND origin = :source AND (type & ${BookType.allBookTypeLocal}) = :bookType
        AND durChapterTime <= :time AND :pos >= 0 AND :chapter >= 0
        AND (:chapterUrl IS NULL OR EXISTS (SELECT 1 FROM chapters
            WHERE bookUrl = :url AND `index` = :chapter AND url = :chapterUrl))""")
    fun saveReaderProgress(
        url: String, source: String, time: Long, chapter: Int, pos: Int, title: String?, chapterUrl: String?, bookType: Int
    ): Int

    @Query("""UPDATE books SET durChapterIndex = :chapter, durChapterPos = :pos,
        durChapterTitle = :title, durChapterTime = :time, syncTime = MAX(syncTime, COALESCE(:synced, syncTime))
        WHERE bookUrl = :url AND origin = :source AND name = :name AND author = :author
        AND :chapter >= 0 AND :pos >= 0""")
    fun setExternalProgress(
        url: String, source: String, name: String, author: String, chapter: Int, pos: Int,
        title: String?, time: Long, synced: Long?
    ): Int

    @Query("""UPDATE books SET syncTime = :synced WHERE bookUrl = :url AND origin = :source
        AND name = :name AND author = :author AND durChapterTitle IS :title
        AND durChapterIndex = :chapter AND durChapterPos = :pos AND durChapterTime = :time AND syncTime <= :synced""")
    fun markProgressSynced(
        url: String, source: String, name: String, author: String, chapter: Int, pos: Int,
        title: String?, time: Long, synced: Long
    ): Int

    @Query("update books set durChapterPos = :pos where bookUrl = :bookUrl")
    fun upProgress(bookUrl: String, pos: Int)

    @Query("update books set `group` = :newGroupId where `group` = :oldGroupId")
    fun upGroup(oldGroupId: Long, newGroupId: Long)

    @Query("update books set `group` = `group` & ~:group where (`group` & :group) != 0")
    fun removeGroup(group: Long)

    @Query("delete from books where type & ${BookType.notShelf} > 0")
    fun deleteNotShelfBook()
}
