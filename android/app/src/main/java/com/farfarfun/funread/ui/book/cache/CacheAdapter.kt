package com.farfarfun.funread.ui.book.cache

import androidx.appcompat.widget.PopupMenu
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ActivityCacheBookBinding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.CacheBook
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall

class CacheAdapter(private val host: CacheActivity) {
    private val panel get() = host.supportFragmentManager.findFragmentById(R.id.cache_body) as? Books
    private var rows = emptyList<Book>()

    internal val nativeToolbar = false

    internal fun toolbar(subtitle: String) {
        panel?.toolbar(subtitle)
    }

    fun attach(binding: ActivityCacheBookBinding) {
        if (panel == null) {
            host.supportFragmentManager.beginTransaction().add(R.id.cache_body, Books()).commitNow()
        }
    }

    fun getItem(index: Int) = rows.getOrNull(index)
    fun getItems() = rows
    fun setItems(items: List<Book>) {
        rows = items
        refresh()
    }

    fun refresh(index: Int? = null) {
        panel?.refresh(index)
    }

    private fun item(book: Book, changed: Boolean = false): Map<String, Any?> {
        val key = book.bookUrl
        val count = host.cacheChapters[key]?.size
        val status = when {
            book.isLocal -> host.getString(R.string.local_book)
            count == null && !changed -> host.getString(R.string.loading)
            else -> host.getString(R.string.download_count, count ?: 0, book.totalChapterNum)
        }
        return mapOf(
            "url" to key, "name" to book.name, "author" to host.getString(R.string.author_show, book.getRealAuthor()),
            "status" to status, "total" to book.totalChapterNum, "local" to book.isLocal,
            "running" to (CacheBook.cacheBookMap[key]?.isStop() == false),
            "progress" to host.exportProgress(key), "message" to host.exportMsg(key)
        )
    }

    class Books : ReaderPane("cache") {
        private val host get() = requireActivity() as CacheActivity
        private val adapter get() = host.adapter
        private var ready = false
        override fun getRenderMode() = RenderMode.surface
        override fun shouldAttachEngineToActivity() = true
        override val labels = mapOf(
            "title" to R.string.offline_cache, "more" to R.string.more_menu, "group" to R.string.group,
            "download" to R.string.action_download, "after" to R.string.menu_download_after,
            "all" to R.string.menu_download_all, "start" to R.string.start, "stop" to R.string.stop,
            "export" to R.string.export
        )
        override fun settings() = mapOf(
            "start" to host.drawableBytes(R.drawable.ic_play_24dp),
            "stop" to host.drawableBytes(R.drawable.ic_stop_black_24dp)
        )

        private val menu by lazy {
            PopupMenu(host, host.window.decorView).apply { inflate(R.menu.book_cache) }.menu
        }

        private fun actions() = menu.let { choices ->
            host.prepareCacheMenu(choices)
            (0 until choices.size()).map { choices.getItem(it) }.filter {
                it.isVisible && it.isEnabled && it.itemId != R.id.menu_download && it.itemId != R.id.menu_book_group
            }
        }

        private fun header(subtitle: String) = mapOf("subtitle" to subtitle, "running" to CacheBook.isRun)

        fun toolbar(subtitle: String) {
            if (ready) channel.invokeMethod("header", header(subtitle))
        }

        private fun snapshot() = adapter.rows.map { adapter.item(it) }

        fun refresh(index: Int?) {
            if (!ready) return
            if (index == null) channel.invokeMethod("rows", snapshot())
            else adapter.getItem(index)?.let { channel.invokeMethod("row", adapter.item(it, true)) }
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    ready = true
                    return header(host.subtitle) + ("rows" to snapshot())
                }
                "back" -> return host.supportFinishAfterTransition()
                "menu" -> return actions().map {
                    mapOf("id" to it.itemId, "title" to it.title.toString(),
                        "checkable" to it.isCheckable, "checked" to it.isChecked)
                }
                "action" -> {
                    val item = actions().firstOrNull { it.itemId == call.arguments } ?: return null
                    host.onCompatOptionsItemSelected(item)
                    return null
                }
                "groups" -> return host.groupList.map { mapOf("id" to it.groupId, "title" to it.groupName) }
                "group" -> return host.changeGroup((call.arguments as Number).toLong())
                "download" -> return host.download(call.arguments as Boolean)
            }
            val index = adapter.rows.indexOfFirst { it.bookUrl == call.arguments }
            val book = adapter.getItem(index) ?: return null
            when (call.method) {
                "toggle" -> if (!book.isLocal) host.toggleDownload(book)
                "export" -> host.export(index)
                else -> error("Unknown cache action")
            }
            return null
        }
    }
}
