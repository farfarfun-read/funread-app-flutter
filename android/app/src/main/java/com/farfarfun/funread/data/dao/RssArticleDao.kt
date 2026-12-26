package com.farfarfun.funread.data.dao

import androidx.room.*
import com.farfarfun.funread.data.entities.RssArticle
import kotlinx.coroutines.flow.Flow

@Dao
interface RssArticleDao {

    @Query("select * from rssArticles where origin = :origin and link = :link")
    fun get(origin: String, link: String): RssArticle?

    @Query(
        """select t1.link, t1.sort, t1.origin, t1.`order`, t1.title, t1.content, 
            t1.description, t1.image, t1.`group`, t1.pubDate, t1.variable, ifNull(t2.read, 0) as read
        from rssArticles as t1 left join rssReadRecords as t2
        on t1.link = t2.record  where origin = :origin and sort = :sort
        order by t1.`order` desc, t1.link"""
    )
    fun flowByOriginSort(origin: String, sort: String): Flow<List<RssArticle>>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg rssArticle: RssArticle)

    @Query("select * from rssArticles where origin = :origin and link in (:links)")
    fun existing(origin: String, links: List<String>): List<RssArticle>

    @Query("select max(`order`) from rssArticles where origin = :origin and sort = :sort")
    fun newestOrder(origin: String, sort: String): Long?

    @Query("delete from rssArticles where origin = :origin and sort = :sort")
    fun deleteSort(origin: String, sort: String)

    @Query("update rssArticles set description = :body, variable = :variable where origin = :origin and link = :link")
    fun updateBody(origin: String, link: String, body: String, variable: String?)

    @Update
    fun update(vararg rssArticle: RssArticle)

    @Query("update rssArticles set origin = :origin where origin = :oldOrigin")
    fun updateOrigin(origin: String, oldOrigin: String)

    @Query("delete from rssArticles where origin = :origin")
    fun delete(origin: String)

}