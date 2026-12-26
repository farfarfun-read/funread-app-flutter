package com.farfarfun.funread.data.dao

import androidx.lifecycle.LiveData
import androidx.room.Dao
import androidx.room.Delete
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Update
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.help.book.unusedGroup
import kotlinx.coroutines.flow.Flow

// A user group occupies one bit. The sign bit is a valid group, unlike negative built-in ids.
internal const val USER_GROUP_SQL = "(groupId > 0 OR groupId = ${Long.MIN_VALUE})"
internal const val GROUP_MASK_SQL = "SELECT COALESCE(sum(groupId), 0) FROM book_groups WHERE $USER_GROUP_SQL"

@Dao
interface BookGroupDao {

    @Query("select * from book_groups where groupId = :id")
    fun getByID(id: Long): BookGroup?

    @Query("select * from book_groups where groupName = :groupName")
    fun getByName(groupName: String): BookGroup?

    @Query("SELECT * FROM book_groups ORDER BY `order`")
    fun flowAll(): Flow<List<BookGroup>>

    @get:Query(
        """
        with const(sumGroupId) as ($GROUP_MASK_SQL)
        SELECT book_groups.* FROM book_groups join const 
        where show > 0 
        and (
            ($USER_GROUP_SQL and exists (select 1 from books where (`group` & book_groups.groupId) != 0))
            or groupId = -1
            or (groupId = -2 and exists (select 1 from books where type & ${BookType.local} > 0))
            or (groupId = -3 and exists (select 1 from books where type & ${BookType.audio} > 0))
            or (groupId = -11 and exists (select 1 from books where type & ${BookType.updateError} > 0))
            or (groupId = -4 
                and exists (
                    select 1 from books 
                    where type & ${BookType.audio} = 0
                    and type & ${BookType.local} = 0
                    and const.sumGroupId & `group` = 0
                )
            )
            or (groupId = -5
                and exists (
                    select 1 from books 
                    where type & ${BookType.audio} = 0
                    and type & ${BookType.local} > 0
                    and const.sumGroupId & `group` = 0
                )
            )
        )
        ORDER BY `order`"""
    )
    val show: LiveData<List<BookGroup>>

    @Query("SELECT * FROM book_groups where $USER_GROUP_SQL ORDER BY `order`")
    fun flowSelect(): Flow<List<BookGroup>>

    @get:Query(GROUP_MASK_SQL)
    val idsSum: Long

    @get:Query("SELECT MAX(`order`) FROM book_groups where $USER_GROUP_SQL")
    val maxOrder: Int

    @get:Query("SELECT * FROM book_groups ORDER BY `order`")
    val all: List<BookGroup>

    @get:Query("select count(*) < 64 from book_groups where $USER_GROUP_SQL")
    val canAddGroup: Boolean

    @Query("update book_groups set show = 1 where groupId = :groupId")
    fun enableGroup(groupId: Long)

    @Query("select groupName from book_groups where $USER_GROUP_SQL and (groupId & :id) != 0")
    fun getGroupNames(id: Long): List<String>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    fun insert(vararg bookGroup: BookGroup)

    @Update
    fun update(vararg bookGroup: BookGroup)

    @Delete
    fun delete(vararg bookGroup: BookGroup)

    fun isInRules(id: Long): Boolean {
        if (id < 0) {
            return true
        }
        return id and (id - 1) == 0L
    }

    fun getUnusedId(): Long = unusedGroup(idsSum)
}
