package com.farfarfun.funread.data.dao

import androidx.room.*
import com.farfarfun.funread.data.entities.RssStar
import kotlinx.coroutines.flow.Flow

@Dao
interface RssStarDao {

    @get:Query("select * from rssStars order by starTime desc")
    val all: List<RssStar>

    @Query("select `group` from rssStars group by `group` order by `group`")
    fun flowGroups(): Flow<List<String>>

    @Query("select * from rssStars where `group` = :group order by starTime desc")
    fun flowByGroup(group: String): Flow<List<RssStar>>

    @Query("select * from rssStars where origin = :origin and link = :link")
    fun get(origin: String, link: String): RssStar?

    @Query("select * from rssStars order by starTime desc")
    fun liveAll(): Flow<List<RssStar>>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg rssStar: RssStar)

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    fun addIfAbsent(star: RssStar)

    @Query("update rssStars set title = :title, `group` = :group, starTime = :time where origin = :origin and link = :link")
    fun edit(origin: String, link: String, title: String, group: String, time: Long): Int

    @Query("update rssStars set description = :body, variable = coalesce(:variable, variable) where origin = :origin and link = :link")
    fun updateBody(origin: String, link: String, body: String, variable: String?)

    @Query("update rssStars set origin = :origin where origin = :oldOrigin")
    fun updateOrigin(origin: String, oldOrigin: String)

    @Query("delete from rssStars where origin = :origin")
    fun delete(origin: String)

    @Query("delete from rssStars where origin = :origin and link = :link")
    fun delete(origin: String, link: String)

    @Query("delete from rssStars where `group` = :group")
    fun deleteByGroup(group: String)

    @Query("delete from rssStars")
    fun deleteAll()
}