package com.farfarfun.funread.ui.book.bookmark

import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.api.BookmarkApi
import com.farfarfun.funread.ui.file.HandleFileContract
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
            BookmarkApi.changes().collectLatest {
                channel.invokeMethod("changed", null)
            }
        }
    }

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "store" -> withContext(IO) { appDb.readHandle() }
        "export" -> {
            model.pendingMarkdown = if (call.arguments as Boolean) withContext(IO) {
                BookmarkApi.markdown()
            } else null
            exportDir.launch { requestCode = if (model.pendingMarkdown == null) 1 else 2 }
        }
        "save", "delete" -> editBookmark(call)
        else -> error("Unknown action")
    }
}

internal suspend fun editBookmark(call: MethodCall) = withContext(IO) {
    val id = requireNotNull(call.argument<Number>("time"))
    require(id is Long || id is Int)
    when (call.method) {
        "delete" -> BookmarkApi.delete(id.toLong())
        "save" -> BookmarkApi.update(id.toLong(), requireNotNull(call.argument<String>("bookText")),
            requireNotNull(call.argument<String>("content")))
        else -> error("Unknown bookmark action")
    }
}
