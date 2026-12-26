package com.farfarfun.funread.api

import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject

/** The HTTP and content-provider protocols share the same writes, including partial batch success. */
internal enum class WebSources {
    Book, Rss;

    fun all(): ReturnData {
        val rows = if (this == Book) appDb.bookSourceDao.all else appDb.rssSourceDao.all
        return if (rows.isEmpty()) {
            ReturnData().setErrorMsg(if (this == Book) "设备源列表为空" else "源列表为空")
        } else ReturnData().setData(rows)
    }

    fun get(url: String?): ReturnData {
        if (url.isNullOrEmpty()) {
            val message = if (this == Book) "参数url不能为空，请指定源地址" else "参数url不能为空，请指定书源地址"
            return ReturnData().setErrorMsg(message)
        }
        val row = if (this == Book) editedBookSource(url) else editedRssSource(url)
        return if (row == null) {
            ReturnData().setErrorMsg(if (this == Book) "未找到源，请检查书源地址" else "未找到源，请检查源地址")
        } else ReturnData().setData(row)
    }

    fun save(body: String?, batch: Boolean): ReturnData = when (this) {
        Book -> saveRows<BookSource>(body, batch) { appDb.bookSourceDao.insert(it) }
        Rss -> saveRows<RssSource>(body, batch) { appDb.rssSourceDao.insert(it) }
    }

    private inline fun <reified T : BaseSource> saveRows(
        body: String?, batch: Boolean, insert: (T) -> Unit
    ): ReturnData {
        val result = ReturnData()
        if (body == null) return result.setErrorMsg(if (batch && this == Book) "数据为空" else "数据不能为空")
        if (!batch) {
            val source = GSON.fromJsonObject<T>(body).getOrElse {
                return result.setErrorMsg(if (this == Book) "转换源失败" else "转换源失败${it.localizedMessage}")
            }
            if (!source.hasSaveFields(batch = false)) return result.setErrorMsg("源名称和URL不能为空")
            insert(source)
            return result.setData("")
        }
        val rows = GSON.fromJsonArray<T>(body).getOrNull()
        if (rows.isNullOrEmpty()) return result.setErrorMsg("转换源失败")
        val saved = ArrayList<T>()
        for (row in rows) {
            if (!row.hasSaveFields(batch = true)) continue
            insert(row)
            saved.add(row)
        }
        return result.setData(saved)
    }

    fun delete(body: String?): ReturnData {
        val result = ReturnData()
        if (this == Book) {
            runCatching {
                val rows = GSON.fromJsonArray<BookSource>(body).getOrThrow()
                SourceRegistry.remove(rows.map { it.bookSourceUrl }, SourceType.book)
            }.onFailure { return result.setErrorMsg(it.localizedMessage ?: "数据格式错误") }
        } else {
            if (body == null) return result.setErrorMsg("没有传递数据")
            val rows = GSON.fromJsonArray<RssSource>(body).getOrNull() ?: return result.setErrorMsg("格式不对")
            SourceRegistry.remove(rows.map { it.sourceUrl }, SourceType.rss)
        }
        return result.setData("已执行")
    }
}
