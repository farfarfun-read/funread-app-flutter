package com.farfarfun.funread.ui.about

import android.content.Context
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.AppContextWrapper
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.lib.theme.secondaryTextColor
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.getInt
import com.farfarfun.funread.utils.putInt
import com.farfarfun.funread.utils.startActivityForBook
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Locale

class ReadRecordActivity : FlutterFragmentActivity() {
    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(AppContextWrapper.wrap(newBase))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "funread/records")
            .setMethodCallHandler { call, result ->
                lifecycleScope.launch {
                    try {
                        when (call.method) {
                            "config" -> result.success(config())
                            "search" -> result.success(search(call.arguments as String))
                            "sort" -> {
                                val sort = call.arguments as Int
                                require(sort in 0..2)
                                LocalConfig.putInt("readRecordSort", sort)
                                result.success(null)
                            }
                            "enable" -> {
                                AppConfig.enableReadRecord = call.arguments as Boolean
                                result.success(null)
                            }
                            "delete" -> {
                                val name = call.arguments as String
                                withContext(IO) { appDb.readRecordDao.deleteByName(name) }
                                result.success(null)
                            }
                            "clear" -> {
                                withContext(IO) { appDb.readRecordDao.clear() }
                                result.success(null)
                            }
                            "open" -> {
                                val name = call.arguments as String
                                val book = withContext(IO) {
                                    appDb.bookDao.findByName(name).firstOrNull()
                                }
                                if (book == null) SearchActivity.start(this@ReadRecordActivity, name)
                                else startActivityForBook(book)
                                result.success(null)
                            }
                            else -> result.notImplemented()
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        result.error("records", e.localizedMessage, null)
                    }
                }
            }
    }

    private fun config() = mapOf(
        "sort" to LocalConfig.getInt("readRecordSort"),
        "enabled" to AppConfig.enableReadRecord,
        "background" to backgroundColor,
        "primary" to primaryColor,
        "text" to primaryTextColor,
        "secondary" to secondaryTextColor,
        "labels" to mapOf(
            "search" to getString(R.string.search),
            "sort" to getString(R.string.sort),
            "byName" to getString(R.string.sort_by_name),
            "byTime" to getString(R.string.reading_time_sort),
            "byDate" to getString(R.string.last_read_time_sort),
            "enable" to getString(R.string.enable_record),
            "total" to getString(R.string.all_read_time),
            "time" to getString(R.string.reading_time_tag),
            "date" to getString(R.string.last_read_time_tag),
            "clear" to getString(R.string.clear),
            "delete" to getString(R.string.delete),
            "confirm" to getString(R.string.sure_del),
            "confirmName" to getString(R.string.sure_del_any),
            "yes" to getString(R.string.yes),
            "no" to getString(R.string.no),
            "retry" to getString(R.string.retry)
        )
    )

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
