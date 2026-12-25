package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.editGroups
import androidx.room.DatabaseView
import com.farfarfun.funread.data.appDb


interface SortableBookSource {
    val bookSourceName: String
    val bookSourceUrl: String
    val enabled: Boolean
    val weight: Int
    val lastUpdateTime: Long
    val respondTime: Long
}

@DatabaseView(
    """select bookSourceUrl, bookSourceName, bookSourceGroup, customOrder, enabled, enabledExplore, 
    (loginUrl is not null and trim(loginUrl) <> '') hasLoginUrl, lastUpdateTime, respondTime, weight, 
    (exploreUrl is not null and trim(exploreUrl) <> '') hasExploreUrl 
    from book_sources""",
    viewName = "book_sources_part"
)
data class BookSourcePart(
    // 地址，包括 http/https
    override var bookSourceUrl: String = "",
    // 名称
    override var bookSourceName: String = "",
    // 分组
    var bookSourceGroup: String? = null,
    // 手动排序编号
    var customOrder: Int = 0,
    // 是否启用
    override var enabled: Boolean = true,
    // 启用发现
    var enabledExplore: Boolean = true,
    // 是否有登录地址
    var hasLoginUrl: Boolean = false,
    // 最后更新时间，用于排序
    override var lastUpdateTime: Long = 0,
    // 响应时间，用于排序
    override var respondTime: Long = 180000L,
    // 智能排序的权重
    override var weight: Int = 0,
    // 是否有发现url
    var hasExploreUrl: Boolean = false
) : SortableBookSource {

    override fun hashCode(): Int {
        return bookSourceUrl.hashCode()
    }

    override fun equals(other: Any?): Boolean {
        return if (other is BookSourcePart) other.bookSourceUrl == bookSourceUrl else false
    }

    fun getDisPlayNameGroup(): String {
        return if (bookSourceGroup.isNullOrBlank()) {
            bookSourceName
        } else {
            String.format("%s (%s)", bookSourceName, bookSourceGroup)
        }
    }

    fun getBookSource(): BookSource? {
        return appDb.bookSourceDao.getBookSource(bookSourceUrl)
    }

    fun addGroup(groups: String) {
        bookSourceGroup = editGroups(bookSourceGroup, add = groups)
    }

    fun removeGroup(groups: String) {
        bookSourceGroup = editGroups(bookSourceGroup, remove = groups)
    }

}

fun List<BookSourcePart>.toBookSource(): List<BookSource> {
    return mapNotNull { it.getBookSource() }
}
