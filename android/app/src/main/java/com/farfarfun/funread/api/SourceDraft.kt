package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.escapeRuleUnits
import com.farfarfun.funread.help.imageClasses
import com.farfarfun.funread.help.restoreRuleUnits
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.foldLongS

internal data class SourceOptions(val enabled: Boolean, val explore: Boolean, val cookies: Boolean, val type: Int = 0)

internal class DraftFields(values: Map<String, String?>) {
    // Gson omits null entries. Keep a cleared field distinct from a key absent from this tab.
    val fields = values.mapValues { it.value.orEmpty() }
}

private fun <T : Any> sourceDraft(
    source: T, options: SourceOptions, autoComplete: Boolean, vararg tabs: DraftFields
): T {
    val classes = if (autoComplete) imageClasses(tabs.asSequence().flatMap { it.fields.values }) else emptySet()
    val input = GSON.toJson(mapOf(
        "source" to source, "rss" to (source is RssSource),
        "options" to listOf(options.enabled, options.explore, options.cookies, options.type),
        "autoComplete" to autoComplete, "foldLongS" to foldLongS,
        "tabs" to tabs.map { it.fields }, "imageClasses" to classes
    ))
    val bytes = input.escapeRuleUnits().toByteArray()
    val output = checkNotNull(NativeCore.appJson(NativeCore.SOURCE_DRAFT, bytes)).decodeToString()
    return checkNotNull(GSON.fromJson(output.restoreRuleUnits(), source.javaClass))
}

internal fun bookSourceDraft(
    original: BookSource?, options: SourceOptions, autoComplete: Boolean,
    base: DraftFields, search: DraftFields, explore: DraftFields,
    info: DraftFields, toc: DraftFields, content: DraftFields
): BookSource = sourceDraft(original ?: BookSource(), options, autoComplete, base, search, explore, info, toc, content)

internal fun rssSourceDraft(
    original: RssSource?, options: SourceOptions, autoComplete: Boolean,
    base: DraftFields, list: DraftFields, web: DraftFields
): RssSource = sourceDraft(original ?: RssSource(), options, autoComplete, base, list, web)
