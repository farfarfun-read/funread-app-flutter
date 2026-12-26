package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.help.ReplaceAnalyzer
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.isJsonArray
import com.farfarfun.funread.utils.isJsonObject
import com.google.gson.JsonParser
import java.io.InputStream

internal class ImportRow<T, L>(val item: T, val local: L?, val name: String, val state: String, var selected: Boolean)

internal class ImportOptions(
    val group: String = "",
    val append: Boolean = false,
    val keepName: Boolean = AppConfig.importKeepName,
    val keepGroup: Boolean = AppConfig.importKeepGroup,
    val keepEnabled: Boolean = AppConfig.importKeepEnable
) {
    fun grouped(current: String?) = if (group.isBlank()) current else importGroup(current, group.trim(), append)
}

internal class RuleImports<T : Any, L : Any>(
    val key: (T) -> Any,
    val name: (T) -> String?,
    val decode: (String) -> List<T>,
    val sources: ((InputStream) -> List<T>)? = null,
    val utf8: Boolean = false,
    val streamFile: Boolean = false,
    val groups: (() -> List<String>)? = null,
    val find: (List<T>) -> List<L?>,
    val updated: (T, L) -> Boolean = { _, _ -> false },
    val selectUpdates: Boolean = true,
    val sameVersion: (L, L) -> Boolean = { before, now -> GSON.toJson(before) == GSON.toJson(now) },
    val merge: (T, L?, ImportOptions) -> T = { item, _, _ -> item },
    val transaction: (() -> Unit) -> Unit = { block -> appDb.runInTransaction { block() } },
    val afterSave: () -> Unit = {},
    val insert: (List<T>) -> Unit
) {
    suspend fun load(input: String) = compare(readImport(input, decode, sources, utf8, streamFile))

    fun edit(row: ImportRow<T, L>, code: String): ImportRow<T, L> {
        require(code.trim().isJsonObject()) { "格式不对" }
        val changed = compare(decode(code.trim())).single()
        if (key(changed.item) != key(row.item)) return changed
        return preview(changed.item, row.local).apply { selected = row.selected }
    }

    fun compare(items: List<T>): List<ImportRow<T, L>> {
        items.forEach { require(key(it).toString().isNotBlank()) { "导入标识不能为空" } }
        val current = find(items)
        return items.mapIndexed { index, item -> preview(item, current[index]) }
    }

    private fun preview(item: T, local: L?): ImportRow<T, L> {
        val newer = local != null && updated(item, local)
        val state = if (local == null) "新增" else if (newer) "更新" else "已有"
        return ImportRow(item, local, name(item).orEmpty(), state, local == null || (newer && selectUpdates))
    }

    fun save(rows: List<ImportRow<T, L>>, options: ImportOptions) {
        val selected = rows.filter { it.selected }
        if (selected.isEmpty()) return
        val keys = hashSetOf<Any>()
        for (row in selected) require(keys.add(key(row.item))) { "${row.name} 的标识重复，请只选择一条" }
        transaction {
            val current = find(selected.map { it.item })
            val merged = selected.mapIndexed { index, row ->
                val before = row.local
                val now = current[index]
                check(if (before == null) now == null else now != null && sameVersion(before, now)) {
                    "${row.name} 已变更，请重新导入"
                }
                merge(row.item, now, options)
            }
            insert(merged)
        }
        afterSave()
    }
}

internal val bookImports = RuleImports<BookSource, BookSourcePart>(
    key = { it.bookSourceUrl }, name = { it.bookSourceName },
    decode = { decodeRules<BookSource>(it) }, sources = { decodeSourceStream<BookSource>(it) },
    streamFile = true,
    groups = { appDb.bookSourceDao.allGroups() },
    find = { items ->
        val urls = items.map { it.bookSourceUrl }
        val old = urls.distinct().chunked(900).flatMap { appDb.bookSourceDao.getBookSourceParts(it) }
            .associateBy { it.bookSourceUrl }
        urls.map { old[it] }
    },
    updated = { item, old -> item.lastUpdateTime > old.lastUpdateTime },
    sameVersion = { old, now -> old.lastUpdateTime == now.lastUpdateTime },
    merge = { item, old, options ->
        val group = if (old != null && options.keepGroup) old.bookSourceGroup else item.bookSourceGroup
        item.copy(
            bookSourceName = if (old != null && options.keepName) old.bookSourceName else item.bookSourceName,
            bookSourceGroup = options.grouped(group),
            enabled = if (old != null && options.keepEnabled) old.enabled else item.enabled,
            enabledExplore = if (old != null && options.keepEnabled) old.enabledExplore else item.enabledExplore,
            customOrder = old?.customOrder ?: item.customOrder
        )
    },
    afterSave = { ContentProcessor.upReplaceRules() },
    insert = { SourceHelp.insertBookSource(*it.toTypedArray()) }
)

internal val rssImports = RuleImports<RssSource, RssSource>(
    key = { it.sourceUrl }, name = { it.sourceName },
    decode = { decodeRules<RssSource>(it) }, sources = { decodeSourceStream<RssSource>(it) },
    groups = { appDb.rssSourceDao.allGroups() },
    find = { items ->
        val urls = items.map { it.sourceUrl }
        val old = urls.distinct().chunked(900).flatMap { appDb.rssSourceDao.getRssSources(*it.toTypedArray()) }
            .associateBy { it.sourceUrl }
        urls.map { old[it] }
    },
    updated = { item, old -> item.lastUpdateTime > old.lastUpdateTime },
    sameVersion = { old, now -> old.lastUpdateTime == now.lastUpdateTime },
    merge = { item, old, options ->
        val group = if (old != null && options.keepGroup) old.sourceGroup else item.sourceGroup
        item.copy(
            sourceName = if (old != null && options.keepName) old.sourceName else item.sourceName,
            sourceGroup = options.grouped(group),
            enabled = if (old != null && options.keepEnabled) old.enabled else item.enabled,
            customOrder = old?.customOrder ?: item.customOrder
        )
    },
    insert = { SourceHelp.insertRssSource(*it.toTypedArray()) }
)

// Old rule lists can omit IDs. Millisecond defaults collide when Gson constructs several rows at once.
private fun numberedRules(text: String): String {
    if (!text.isJsonArray()) return text
    val items = JsonParser.parseString(text).asJsonArray
    val used = items.mapNotNull { it.asJsonObject["id"]?.takeUnless { id -> id.isJsonNull }?.asLong }.toHashSet()
    var next = System.currentTimeMillis()
    var changed = false
    for (item in items) {
        val row = item.asJsonObject
        if (row["id"]?.isJsonNull == false) continue
        while (!used.add(next)) next++
        row.addProperty("id", next++)
        changed = true
    }
    return if (changed) items.toString() else text
}

internal val replaceImports = RuleImports<ReplaceRule, ReplaceRule>(
    key = { it.id }, name = { if (it.group.isNullOrBlank()) it.name else "${it.name}(${it.group})" },
    decode = {
        if (it.isJsonArray()) ReplaceAnalyzer.jsonToReplaceRules(numberedRules(it)).getOrThrow()
        else listOf(ReplaceAnalyzer.jsonToReplaceRule(it).getOrThrow())
    },
    utf8 = true,
    groups = { appDb.replaceRuleDao.allGroups() },
    find = { items -> items.map { appDb.replaceRuleDao.findById(it.id) } },
    updated = { item, old ->
        item.pattern != old.pattern || item.replacement != old.replacement ||
            item.isRegex != old.isRegex || item.scope != old.scope
    },
    selectUpdates = false,
    merge = { item, _, options -> item.copy(group = options.grouped(item.group)) },
    afterSave = { ContentProcessor.upReplaceRules() },
    insert = { appDb.replaceRuleDao.insert(*it.toTypedArray()) }
)

internal val dictImports = RuleImports<DictRule, DictRule>(
    key = { it.name }, name = { it.name }, decode = { decodeRules<DictRule>(it) },
    find = { items -> items.map { appDb.dictRuleDao.getByName(it.name) } },
    insert = { appDb.dictRuleDao.insert(*it.toTypedArray()) }
)

internal val ttsImports = RuleImports<HttpTTS, HttpTTS>(
    key = { it.id }, name = { it.name },
    decode = {
        if (it.isJsonArray()) HttpTTS.fromJsonArray(numberedRules(it)).getOrThrow()
        else listOf(HttpTTS.fromJson(it).getOrThrow())
    },
    find = { items -> items.map { appDb.httpTTSDao.get(it.id) } },
    updated = { item, old -> item.lastUpdateTime > old.lastUpdateTime },
    afterSave = { SpeechEngines.refreshIfChanged() },
    insert = { appDb.httpTTSDao.insert(*it.toTypedArray()) }
)

internal val tocImports = RuleImports<TxtTocRule, TxtTocRule>(
    key = { it.id }, name = { it.name }, decode = { decodeRules<TxtTocRule>(numberedRules(it)) },
    find = { items -> items.map { appDb.txtTocRuleDao.get(it.id) } },
    insert = { appDb.txtTocRuleDao.insert(*it.toTypedArray()) }
)

internal val themeImports = RuleImports<ThemeConfig.Config, ThemeConfig.Config>(
    key = { it.themeName }, name = { it.themeName }, decode = { decodeRules<ThemeConfig.Config>(it) },
    find = { items ->
        synchronized(ThemeConfig) {
            val old = ThemeConfig.configList.associateBy { it.themeName }
            items.map { old[it.themeName] }
        }
    },
    updated = { item, old -> item != old },
    transaction = { block -> synchronized(ThemeConfig) { block() } },
    insert = { ThemeConfig.importConfigs(it) }
)
