package com.farfarfun.funread.model

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.utils.isAbsUrl

internal fun debugTarget(key: String): Int {
    return when {
        key.isAbsUrl() -> 1
        key.contains("::") -> 2
        key.startsWith("++") -> 3
        key.startsWith("--") -> 4
        else -> 0
    }
}

internal fun checkTime(elapsed: Long, timeout: Long, passed: Boolean) =
    if (passed) elapsed else timeout + elapsed

internal fun checkGroups(stage: SourceCheck, search: Boolean, passed: Boolean): String {
    val type = if (search) "搜索" else "发现"
    return when (stage) {
        SourceCheck.Rule -> if (search) "搜索链接规则为空" else "发现规则为空"
        SourceCheck.List -> "${type}失效"
        SourceCheck.Toc -> "${type}目录失效"
        SourceCheck.Content -> if (passed) "${type}目录失效,${type}正文失效" else "${type}正文失效"
    }
}

internal fun sourceScore(total: Int, old: Int, score: Int) = total + (score - old)

internal fun sourceComment(notes: String, error: String?): String {
    if (error != null) return "// Error: $error" + if (notes.isBlank()) "" else "\n\n$notes"
    return notes.split("\n\n").filterNot { it.startsWith("// Error: ") }.joinToString("\n")
}

internal fun invalidGroups(groups: Set<String>) =
    groups.filter { "失效" in it || it == "校验超时" }.joinToString()

internal fun splitGroups(value: String) =
    value.split(AppPattern.splitGroupRegex).map { it.trim() }.filterNot { it.isBlank() }.toTypedArray()


internal fun editGroups(current: String?, remove: String = "", add: String = ""): String? {
    if (current == null) return add.ifEmpty { null }
    val groups = splitGroups(current).toHashSet()
    val removed = splitGroups(remove).toSet()
    if (removed.isNotEmpty() && groups.none { it in removed }) return current
    groups.removeAll(removed)
    groups.addAll(splitGroups(add))
    return groups.joinToString(",").ifEmpty { add }
}

internal fun rssDebugStep(empty: Boolean, articles: Boolean, description: Boolean, content: Boolean) = when {
    empty -> 0
    !articles || description -> 1
    !content -> 2
    else -> 3
}
