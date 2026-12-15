package com.farfarfun.funread.model

import android.content.Context
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.service.CheckSourceService
import com.farfarfun.funread.utils.startService
import splitties.init.appCtx

internal enum class SourceCheck {
    Rule, List, Toc, Content;

    fun groups(search: Boolean, passed: Boolean): String {
        if (NativeCore.available) NativeCore.checkGroups(ordinal, search, passed)?.let { return it }
        val type = if (search) "搜索" else "发现"
        return when (this) {
            Rule -> if (search) "搜索链接规则为空" else "发现规则为空"
            List -> "${type}失效"
            Toc -> "${type}目录失效"
            Content -> if (passed) "${type}目录失效,${type}正文失效" else "${type}正文失效"
        }
    }

    fun update(source: BookSource, search: Boolean, passed: Boolean): Boolean {
        val names = groups(search, passed)
        // Each removal rebuilds the JVM HashSet, which affects group order in Room.
        if (passed) names.split(',').forEach { source.removeGroup(it) } else source.addGroup(names)
        return passed
    }
}

object CheckSource {
    var keyword = "我的"

    //校验设置
    var timeout = CacheManager.getLong("checkSourceTimeout") ?: 180000L
    var checkSearch = CacheManager.get("checkSearch")?.toBoolean() ?: true
    var checkDiscovery = CacheManager.get("checkDiscovery")?.toBoolean() ?: true
    var checkInfo = CacheManager.get("checkInfo")?.toBoolean() ?: true
    var checkCategory = CacheManager.get("checkCategory")?.toBoolean() ?: true
    var checkContent = CacheManager.get("checkContent")?.toBoolean() ?: true
    val summary get() = upSummary()

    fun start(context: Context, sources: List<BookSourcePart>) {
        val selectedIds = sources.map {
            it.bookSourceUrl
        }
        IntentData.put("checkSourceSelectedIds", selectedIds)
        context.startService<CheckSourceService> {
            action = IntentAction.start
        }
    }

    fun stop(context: Context) {
        context.startService<CheckSourceService> {
            action = IntentAction.stop
        }
    }

    fun resume(context: Context) {
        context.startService<CheckSourceService> {
            action = IntentAction.resume
        }
    }

    fun putConfig() {
        CacheManager.put("checkSourceTimeout", timeout)
        CacheManager.put("checkSearch", checkSearch)
        CacheManager.put("checkDiscovery", checkDiscovery)
        CacheManager.put("checkInfo", checkInfo)
        CacheManager.put("checkCategory", checkCategory)
        CacheManager.put("checkContent", checkContent)
    }

    private fun upSummary(): String {
        var checkItem = ""
        if (checkSearch) checkItem = "$checkItem ${appCtx.getString(R.string.search)}"
        if (checkDiscovery) checkItem = "$checkItem ${appCtx.getString(R.string.discovery)}"
        if (checkInfo) checkItem = "$checkItem ${appCtx.getString(R.string.source_tab_info)}"
        if (checkCategory) checkItem = "$checkItem ${appCtx.getString(R.string.chapter_list)}"
        if (checkContent) checkItem = "$checkItem ${appCtx.getString(R.string.main_body)}"
        return appCtx.getString(
            R.string.check_source_config_summary,
            (timeout / 1000).toString(),
            checkItem
        )
    }
}
