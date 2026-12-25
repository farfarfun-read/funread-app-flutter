package com.farfarfun.funread.data.dao

import androidx.room.*
import com.farfarfun.funread.data.entities.DictRule
import kotlinx.coroutines.flow.Flow


@Dao
interface DictRuleDao {

    @get:Query("select * from dictRules order by sortNumber")
    val all: List<DictRule>

    @get:Query("select * from dictRules where enabled = 1 order by sortNumber")
    val enabled: List<DictRule>

    @Query("select * from dictRules order by sortNumber")
    fun flowAll(): Flow<List<DictRule>>

    @Query("select * from dictRules where name = :name")
    fun getByName(name: String): DictRule?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg dictRule: DictRule)

    @Query("UPDATE dictRules SET enabled = :value WHERE name = :name")
    fun enable(name: String, value: Boolean)

    @Query("UPDATE dictRules SET sortNumber = :value WHERE name = :name")
    fun upOrder(name: String, value: Int)

    @Query("UPDATE dictRules SET name = :name, urlRule = :url, showRule = :show WHERE name = :original")
    fun edit(original: String, name: String, url: String, show: String)

    @Delete
    fun delete(vararg dictRule: DictRule)

}