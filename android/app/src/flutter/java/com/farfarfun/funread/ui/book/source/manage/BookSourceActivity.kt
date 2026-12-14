package com.farfarfun.funread.ui.book.source.manage

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall

class BookSourceActivity : BookSourceHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.book_source_body) as? Sources
    override val sources get() = panel?.rows.orEmpty()
    override val selection get() = panel?.selection.orEmpty()

    override fun initSourceList() {
        binding.recyclerView.visibility = View.GONE
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.book_source_body, Sources()).commitNow()
        }
    }

    override fun displaySources(rows: List<BookSourcePart>) {
        panel?.showSources(rows)
    }

    override fun refreshMessages(first: Int, last: Int) {
        panel?.refreshMessages()
    }

    override fun selectAll(selectAll: Boolean) {
        panel?.selectAll(selectAll)
    }

    override fun revertSelection() = selectAll(false)

    override fun checkSelectedInterval() {
        panel?.selectInterval()
    }

    class Sources : RuleListPane<BookSourcePart>(toc = false) {
        private val host get() = requireActivity() as BookSourceActivity
        private val headers = hashMapOf<String, String>()
        private val messages = hashMapOf<String, List<Any>>()
        override val dragDirection: Int? get() = when {
            !host.canDrag -> null
            host.sortAscending -> 1
            else -> -1
        }

        override val labels = super.labels + mapOf(
            "login" to R.string.login, "search" to R.string.search, "debug" to R.string.debug,
            "enableExplore" to R.string.enable_explore, "disableExplore" to R.string.disable_explore,
            "exploreOn" to R.string.tag_explore_enabled, "exploreOff" to R.string.tag_explore_disabled
        )

        fun showSources(items: List<BookSourcePart>) {
            headers.clear()
            messages.clear()
            var previous: String? = null
            for (source in items) {
                val key = id(source)
                if (host.groupSourcesByDomain) {
                    val domain = host.getSourceHost(key)
                    if (domain != previous) headers[key] = domain
                    previous = domain
                }
                status(key)?.let { messages[key] = it }
            }
            display(items)
        }

        fun selectInterval() {
            val first = rows.indexOfFirst { id(it) in selected }
            if (first < 0) return
            val last = rows.indexOfLast { id(it) in selected }
            for (i in first..last) selected.add(id(rows[i]))
            refresh()
        }

        private fun status(key: String): List<Any>? {
            val text = Debug.debugMessageMap[key]?.takeIf { it.isNotEmpty() } ?: return null
            val pending = "成功" !in text && "失败" !in text
            if (pending && !Debug.isChecking) Debug.updateFinalMessage(key, "校验失败")
            return listOf(Debug.debugMessageMap[key] ?: text, pending && Debug.isChecking)
        }

        fun refreshMessages() {
            if (!ready) return
            val changed = mutableMapOf<String, List<Any>?>()
            for (row in rows) {
                val key = id(row)
                val next = status(key)
                if (messages[key] == next) continue
                if (next == null) messages.remove(key) else messages[key] = next
                changed[key] = next
            }
            if (changed.isNotEmpty()) channel.invokeMethod("messages", changed)
        }

        override fun id(row: BookSourcePart) = row.bookSourceUrl
        override fun order(row: BookSourcePart) = row.customOrder
        override fun fields(row: BookSourcePart) = mapOf(
            "name" to row.getDisPlayNameGroup(), "enabled" to row.enabled,
            "host" to headers[id(row)], "status" to messages[id(row)],
            "manual" to (host.sort == BookSourceSort.Default), "drag" to host.canDrag,
            "login" to row.hasLoginUrl, "explore" to row.enabledExplore.takeIf { row.hasExploreUrl }
        )

        override fun reorder(changes: Map<BookSourcePart, Int>) {
            host.upOrder(changes.map { (row, order) -> row.copy(customOrder = order) })
        }

        override fun action(row: BookSourcePart, call: MethodCall) {
            when (call.method) {
                "edit" -> host.edit(row)
                "enable" -> host.enable(requireNotNull(call.argument<Boolean>("enabled")), row)
                "top" -> host.toTop(row)
                "bottom" -> host.toBottom(row)
                "login" -> host.startActivity<SourceLoginActivity> {
                    putExtra("type", "bookSource")
                    putExtra("key", id(row))
                }
                "search" -> host.searchBook(row)
                "debug" -> host.debug(row)
                "delete" -> {
                    host.del(row)
                    selected.remove(id(row))
                }
                "enableExplore", "disableExplore" -> host.enableExplore(!row.enabledExplore, row)
                else -> error("Unknown book source action")
            }
        }
    }
}
