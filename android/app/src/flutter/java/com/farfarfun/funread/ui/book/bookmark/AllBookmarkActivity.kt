package com.farfarfun.funread.ui.book.bookmark

import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.GSON
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class AllBookmarkActivity : ReaderFlutterActivity("bookmarks") {
    private val model by viewModels<AllBookmarkViewModel>()
    private val exportDir = registerForActivityResult(HandleFileContract()) { result ->
        result.uri?.let {
            if (result.requestCode == 1) model.exportBookmark(it)
            if (result.requestCode == 2) model.exportBookmarkMd(it, model.pendingMarkdown)
        }
        model.pendingMarkdown = null
    }

    override val labels = mapOf(
        "title" to R.string.all_bookmark, "bookmark" to R.string.bookmark,
        "content" to R.string.content, "note" to R.string.note_content,
        "export" to R.string.export, "markdown" to R.string.export_md
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        lifecycleScope.launch {
            appDb.bookmarkDao.flowAll().collectLatest {
                channel.invokeMethod("changed", null)
            }
        }
    }

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "all" -> withContext(IO) { GSON.toJson(appDb.bookmarkDao.all) }
        "export" -> {
            model.pendingMarkdown = call.arguments as String?
            exportDir.launch { requestCode = if (model.pendingMarkdown == null) 1 else 2 }
        }
        "save", "delete" -> withContext(IO) {
            val id = requireNotNull(call.argument<Number>("time")).toLong()
            val mark = requireNotNull(appDb.bookmarkDao.findByTime(id))
            if (call.method == "delete") {
                appDb.bookmarkDao.delete(mark)
            } else {
                mark.bookText = requireNotNull(call.argument<String>("bookText"))
                mark.content = requireNotNull(call.argument<String>("content"))
                appDb.bookmarkDao.update(mark)
            }
        }
        else -> error("Unknown action")
    }
}
