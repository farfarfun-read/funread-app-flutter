package com.farfarfun.funread.ui.rss.favorites

import android.content.Intent
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.api.RssFavoritesApi
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class RssFavoritesActivity : ReaderFlutterActivity("favorites") {
    override val labels = mapOf(
        "title" to R.string.favorites, "group" to R.string.group,
        "deleteGroup" to R.string.delete_select_group, "deleteAll" to R.string.delete_all,
        "prompt" to R.string.draw, "confirm" to R.string.sure_del,
        "all" to R.string.all, "favorite" to R.string.favorite,
        "yes" to R.string.yes, "no" to R.string.no, "cover" to R.string.img_cover
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        lifecycleScope.launch {
            RssFavoritesApi.changes().collect {
                channel.invokeMethod("changed", null)
            }
        }
    }

    override suspend fun handle(call: MethodCall): Any? = withContext(IO) {
        when (call.method) {
            "store" -> appDb.readHandle()
            "deleteGroup" -> RssFavoritesApi.deleteGroup(call.arguments as String)
            "deleteAll" -> RssFavoritesApi.deleteAll()
            else -> {
                val origin = requireNotNull(call.argument<String>("origin"))
                val link = requireNotNull(call.argument<String>("link"))
                if (call.method == "delete") return@withContext RssFavoritesApi.delete(origin, link)
                val mark = RssFavoritesApi.lookup(origin, link) ?: return@withContext null
                when (call.method) {
                    "open" -> withContext(kotlinx.coroutines.Dispatchers.Main) {
                        startActivity(Intent(this@RssFavoritesActivity, ReadRssActivity::class.java)
                            .putExtra("title", mark.title).putExtra("origin", origin).putExtra("link", link))
                    }
                    "image" -> readerImage(origin, mark.image, 94, 68)
                    else -> error("Unknown action")
                }
            }
        }
    }
}
