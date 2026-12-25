package com.farfarfun.funread.data.dao

import androidx.room.*
import com.farfarfun.funread.data.entities.TxtTocRule
import kotlinx.coroutines.flow.Flow

@Dao
interface TxtTocRuleDao {

    @Query("select * from txtTocRules order by serialNumber")
    fun observeAll(): Flow<List<TxtTocRule>>

    @get:Query("select * from txtTocRules order by serialNumber")
    val all: List<TxtTocRule>

    @get:Query("select * from txtTocRules where enable = 1 order by serialNumber")
    val enabled: List<TxtTocRule>

    @get:Query("select * from txtTocRules where enable != 1 order by serialNumber")
    val disabled: List<TxtTocRule>

    @get:Query("select count(*) from txtTocRules")
    val count: Int

    @Query("select * from txtTocRules where id = :id")
    fun get(id: Long): TxtTocRule?

    @get:Query("select ifNull(min(serialNumber), 0) from txtTocRules")
    val minOrder: Int

    @get:Query("select ifNull(max(serialNumber), 0) from txtTocRules")
    val maxOrder: Int

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg rule: TxtTocRule)

    @Query("UPDATE txtTocRules SET enable = :value WHERE id = :key")
    fun enable(key: Long, value: Boolean)

    @Query("UPDATE txtTocRules SET serialNumber = :value WHERE id = :key")
    fun upOrder(key: Long, value: Int)

    @Update(onConflict = OnConflictStrategy.REPLACE)
    fun update(vararg rule: TxtTocRule)

    @Query("UPDATE txtTocRules SET name = :name, rule = :rule, example = :example WHERE id = :id")
    fun edit(id: Long, name: String, rule: String, example: String?)

    @Delete
    fun delete(vararg rule: TxtTocRule)

    @Query("delete from txtTocRules where id < 0")
    fun deleteDefault()
}