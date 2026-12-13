package com.farfarfun.funread.ui.rss.favorites

import android.content.Intent
import android.graphics.Bitmap
import androidx.lifecycle.lifecycleScope
import com.bumptech.glide.Glide
import com.bumptech.glide.request.RequestOptions
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.glide.ImageLoader
import com.farfarfun.funread.help.glide.OkHttpModelLoader
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.utils.GSON
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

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
            appDb.rssStarDao.liveAll().collect {
                channel.invokeMethod("changed", null)
            }
        }
    }

    override suspend fun handle(call: MethodCall): Any? = withContext(IO) {
        val dao = appDb.rssStarDao
        when (call.method) {
            "all" -> GSON.toJson(dao.all.map {
                mapOf("title" to it.title, "origin" to it.origin, "link" to it.link,
                    "image" to it.image, "group" to it.group, "pubDate" to it.pubDate)
            })
            "deleteGroup" -> dao.deleteByGroup(call.arguments as String)
            "deleteAll" -> dao.deleteAll()
            else -> {
                val origin = requireNotNull(call.argument<String>("origin"))
                val link = requireNotNull(call.argument<String>("link"))
                val mark = dao.get(origin, link) ?: return@withContext null
                when (call.method) {
                    "delete" -> dao.delete(origin, link)
                    "open" -> withContext(kotlinx.coroutines.Dispatchers.Main) {
                        startActivity(Intent(this@RssFavoritesActivity, ReadRssActivity::class.java)
                            .putExtra("title", mark.title).putExtra("origin", origin).putExtra("link", link))
                    }
                    "image" -> {
                        val scale = resources.displayMetrics.density
                        val future = ImageLoader.loadBitmap(applicationContext, mark.image)
                            .apply(RequestOptions().set(OkHttpModelLoader.sourceOriginOption, origin))
                            .centerCrop().submit((94 * scale).toInt(), (68 * scale).toInt())
                        try {
                            val bytes = ByteArrayOutputStream()
                            future.get().compress(Bitmap.CompressFormat.PNG, 100, bytes)
                            bytes.toByteArray()
                        } finally {
                            Glide.with(applicationContext).clear(future)
                        }
                    }
                    else -> error("Unknown action")
                }
            }
        }
    }
}
