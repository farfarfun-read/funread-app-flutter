package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.NativeCore

// Gson iterates declared fields. ART and the host JVM may enumerate them differently.
private val sortedFields by lazy {
    val fields = BookProgress::class.java.declaredFields
        .filterNot { java.lang.reflect.Modifier.isStatic(it.modifiers) || it.isSynthetic }
        .map { it.name }
    val keys = listOf("name", "author", "durChapterIndex", "durChapterPos", "durChapterTime", "durChapterTitle")
    when (fields) {
        keys -> false
        keys.sorted() -> true
        else -> null
    }
}

internal fun readProgress(json: String) = NativeCore.readProgress(json.toCharArray())

internal fun BookProgress.encodeProgress(): ByteArray? = sortedFields?.let { sorted ->
    NativeCore.writeProgress(name.toCharArray(), author.toCharArray(), durChapterIndex,
        durChapterPos, durChapterTime, durChapterTitle?.toCharArray(), sorted)
}
