package com.farfarfun.funread.ui.book.changecover

import android.view.View
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.ui.main.bookshelf.ShelfPane
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall

class CoverAdapter(private val host: ChangeCoverDialog) {
    private var books = emptyList<SearchBook>()
    private val panel get() = host.childFragmentManager.findFragmentById(R.id.cover_results) as? Covers

    fun attach(view: RecyclerView) {
        view.visibility = View.GONE
        if (panel == null) {
            host.childFragmentManager.beginTransaction().add(R.id.cover_results, Covers()).commitNow()
        }
    }

    fun setItems(items: List<SearchBook>) {
        books = items
        if (host.isAdded) panel?.refresh()
    }

    private fun rows() = books.map {
        mapOf("url" to it.bookUrl, "name" to it.name, "author" to it.author, "cover" to it.coverUrl,
            "origin" to it.origin, "source" to it.originName)
    }

    class Covers : ReaderPane("changeCover") {
        private val dialog get() = requireParentFragment() as ChangeCoverDialog
        private var ready = false
        override val labels = mapOf("cover" to R.string.img_cover)

        override fun shouldAttachEngineToActivity() = true

        override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
            super.configureFlutterEngine(flutterEngine)
            flutterEngine.platformViewsController.registry.registerViewFactory("funread/cover", ShelfPane.Covers())
        }

        fun refresh() {
            if (ready) channel.invokeMethod("rows", dialog.adapter.rows())
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    ready = true
                    return dialog.adapter.rows()
                }
                "select" -> {
                    val url = call.argument<String>("url")
                    val cover = call.argument<String>("cover")
                    val item = dialog.adapter.books.firstOrNull { it.bookUrl == url && it.coverUrl == cover }
                    if (item != null) dialog.changeTo(item.coverUrl.orEmpty())
                }
                else -> error("Unknown cover action")
            }
            return null
        }
    }
}
