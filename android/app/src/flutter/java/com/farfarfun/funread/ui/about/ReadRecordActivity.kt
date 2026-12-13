package com.farfarfun.funread.ui.about

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.getInt
import com.farfarfun.funread.utils.putInt
import com.farfarfun.funread.utils.startActivityForBook
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Locale

class ReadRecordActivity : ReaderFlutterActivity("records") {
    override val labels = mapOf(
        "search" to R.string.search, "sort" to R.string.sort,
        "byName" to R.string.sort_by_name, "byTime" to R.string.reading_time_sort,
        "byDate" to R.string.last_read_time_sort, "enable" to R.string.enable_record,
        "total" to R.string.all_read_time, "time" to R.string.reading_time_tag,
        "date" to R.string.last_read_time_tag, "clear" to R.string.clear,
        "confirm" to R.string.sure_del, "confirmName" to R.string.sure_del_any,
        "yes" to R.string.yes, "no" to R.string.no
    )

    override fun settings() = mapOf(
        "sort" to LocalConfig.getInt("readRecordSort"),
        "enabled" to AppConfig.enableReadRecord
    )

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "search" -> search(call.arguments as String)
        "sort" -> {
            val sort = call.arguments as Int
            require(sort in 0..2)
            LocalConfig.putInt("readRecordSort", sort)
        }
        "enable" -> {
            AppConfig.enableReadRecord = call.arguments as Boolean
            Unit
        }
        "delete" -> withContext(IO) { appDb.readRecordDao.deleteByName(call.arguments as String) }
        "clear" -> withContext(IO) { appDb.readRecordDao.clear() }
        "open" -> {
            val name = call.arguments as String
            val book = withContext(IO) { appDb.bookDao.findByName(name).firstOrNull() }
            if (book == null) SearchActivity.start(this, name)
            else startActivityForBook(book)
            Unit
        }
        else -> error("Unknown action")
    }

    private suspend fun search(query: String): String = withContext(IO) {
        val sort = LocalConfig.getInt("readRecordSort")
        val date = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault())
        val matches = appDb.readRecordDao.search(query)
        val records = if (sort == 1 || sort == 2) matches else {
            matches.sortedWith { a, b -> a.bookName.cnCompare(b.bookName) }
        }
        GSON.toJson(mapOf(
            "total" to appDb.readRecordDao.allTime,
            "sort" to sort,
            "records" to records.map {
                mapOf("bookName" to it.bookName, "readTime" to it.readTime,
                    "lastRead" to it.lastRead, "date" to date.format(it.lastRead))
            }
        ))
    }
}
