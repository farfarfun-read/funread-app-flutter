package com.farfarfun.funread.ui.about

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.api.ReadRecordApi
import com.farfarfun.funread.utils.readerIntent
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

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

    override fun settings() = ReadRecordApi.settings()

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "store" -> withContext(IO) { appDb.readHandle() }
        "sort" -> ReadRecordApi.sort(call.arguments as Int)
        "enable" -> ReadRecordApi.enable(call.arguments as Boolean)
        "delete" -> withContext(IO) { ReadRecordApi.delete(call.arguments as String) }
        "clear" -> withContext(IO) { ReadRecordApi.clear() }
        "open" -> {
            val name = call.arguments as String
            val target = withContext(IO) { ReadRecordApi.target(name) }
            if (target == null) SearchActivity.start(this, name)
            else startActivity(readerIntent(target))
            Unit
        }
        else -> error("Unknown action")
    }
}
