package com.farfarfun.funread.model

internal fun debugTarget(key: String) = NativeCore.debugTarget(key.toCharArray()).also { check(it >= 0) }

internal fun checkTime(elapsed: Long, timeout: Long, passed: Boolean) =
    NativeCore.checkTime(elapsed, timeout, passed)

internal fun checkGroups(stage: SourceCheck, search: Boolean, passed: Boolean) =
    checkNotNull(NativeCore.checkGroups(stage.ordinal, search, passed))

internal fun sourceScore(total: Int, old: Int, score: Int) = NativeCore.sourceScore(total, old, score)

internal fun sourceComment(notes: String, error: String?) =
    checkNotNull(NativeCore.sourceComment(notes.toCharArray(), error?.toCharArray())).concatToString()

internal fun invalidGroups(groups: Set<String>) =
    checkNotNull(NativeCore.invalidGroups(groups.joinToString(",").toCharArray())).concatToString()

internal fun splitGroups(value: String): Array<String> {
    val offsets = checkNotNull(NativeCore.groupRanges(value.toCharArray()))
    return Array(offsets.size / 2) { i -> value.substring(offsets[i * 2], offsets[i * 2 + 1]) }
}


internal fun editGroups(current: String?, remove: String = "", add: String = ""): String? {
    if (current == null) return add.ifEmpty { null }
    val groups = splitGroups(current).toHashSet()
    val updated = checkNotNull(NativeCore.editGroups(
        current.toCharArray(), remove.toCharArray(), add.toCharArray()
    )).concatToString()
    if (remove.isNotEmpty() && updated == current) return current
    // Preserve the device HashSet iteration order used in exported source JSON.
    val names = splitGroups(updated).toSet()
    groups.retainAll(names)
    groups.addAll(names)
    return groups.joinToString(",").ifEmpty { add }
}

internal fun rssDebugStep(empty: Boolean, articles: Boolean, description: Boolean, content: Boolean) =
    NativeCore.rssDebugStep(empty, articles, description, content)
