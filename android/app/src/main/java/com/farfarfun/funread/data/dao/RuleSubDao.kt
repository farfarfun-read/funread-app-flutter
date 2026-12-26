package com.farfarfun.funread.data.dao

import androidx.room.*
import com.farfarfun.funread.data.entities.RuleSub
import kotlinx.coroutines.flow.Flow

@Dao
interface RuleSubDao {

    @get:Query("select * from ruleSubs order by customOrder")
    val all: List<RuleSub>

    @Query("select * from ruleSubs order by customOrder")
    fun flowAll(): Flow<List<RuleSub>>

    @get:Query("select coalesce(max(customOrder), 0) from ruleSubs")
    val maxOrder: Int

    @Query("select * from ruleSubs where url = :url")
    fun findByUrl(url: String): RuleSub?

    @Query("select * from ruleSubs where id = :id")
    fun get(id: Long): RuleSub?

    @Query("update ruleSubs set customOrder = :order where id = :id")
    fun upOrder(id: Long, order: Int)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg ruleSub: RuleSub)

    @Delete
    fun delete(vararg ruleSub: RuleSub)

    @Update
    fun update(vararg ruleSub: RuleSub)
}