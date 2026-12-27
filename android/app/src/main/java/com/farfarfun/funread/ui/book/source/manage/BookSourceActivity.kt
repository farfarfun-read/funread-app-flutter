package com.farfarfun.funread.ui.book.source.manage

import com.farfarfun.funread.api.BookSourceSort
import com.farfarfun.funread.api.sameSourceEntry

import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall

class BookSourceActivity : BookSourceHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.book_source_body) as? Sources
    override val sources get() = panel?.rows.orEmpty()
    override val selection get() = panel?.selection.orEmpty()

    override fun initSourceList() {
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.book_source_body, Sources()).commitNow()
        }
    }

    override fun setFilter(value: String) {
        panel?.setFilter(value)
        upBookSource(value)
    }

    override fun upGroupMenu() {
        panel?.setGroups(groups.toList())
    }

    override fun displaySources(rows: List<BookSourcePart>) {
        panel?.showSources(rows)
    }

    override fun showCheckProgress(message: String?) {
        panel?.showCheckProgress(message)
    }

    override fun refreshMessages(first: Int, last: Int) {
        panel?.refreshMessages()
    }

    override fun checkSelectedInterval() {
        panel?.selectInterval()
    }

    class Sources : RuleListPane<BookSourcePart>(batchMenu = R.menu.book_source_sel,
        ruleMenu = R.menu.book_source, searchHint = R.string.search_book_source) {
        override fun filter(value: String) = host.upBookSource(value)
        private val host get() = requireActivity() as BookSourceActivity
        private val headers = hashMapOf<String, String>()
        private val messages = hashMapOf<String, List<Any>>()
        override val dragDirection: Int? get() = host.dragDirection

        override val labels = super.labels + mapOf(
            "login" to R.string.login, "search" to R.string.search, "debug" to R.string.debug,
            "enableExplore" to R.string.enable_explore, "disableExplore" to R.string.disable_explore,
            "exploreOn" to R.string.tag_explore_enabled, "exploreOff" to R.string.tag_explore_disabled
        )

        private var checking: String? = null

        fun showCheckProgress(message: String?) {
            checking = message
            if (ready) channel.invokeMethod("checking", message)
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "stopCheck") {
                if (checking != null) CheckSource.stop(host)
                return null
            }
            val result = super.handle(call)
            if (call.method == "ready") channel.invokeMethod("checking", checking)
            return result
        }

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
            display(items, BookSourcePart::sameSourceEntry)
        }

        private fun status(key: String): List<Any>? =
            Debug.validationStatus(key)?.let { (text, pending) -> listOf(text, pending) }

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
            "manual" to (host.sort == BookSourceSort.Default), "drag" to (dragDirection != null),
            "login" to row.hasLoginUrl, "explore" to row.enabledExplore.takeIf { row.hasExploreUrl }
        )

        override fun reorder(changes: Map<BookSourcePart, Int>) {
            host.viewModel.reorder(changes)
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
                "delete" -> host.del(row)
                "enableExplore", "disableExplore" -> host.enableExplore(call.method == "enableExplore", row)
                else -> error("Unknown book source action")
            }
        }
    }
}
