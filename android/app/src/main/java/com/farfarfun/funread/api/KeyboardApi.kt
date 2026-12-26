package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.KeyboardAssist
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import kotlinx.coroutines.flow.map

internal fun keyboardKeys() = appDb.keyboardAssistsDao.flowByType(0).map { rows ->
    rows.map { listOf(it.key, it.value) }
}

internal class KeyboardApi {
    private var snapshot: List<KeyboardAssist>? = null

    @Synchronized
    fun rows(change: Map<String, Any>?): List<Map<String, Any>> {
        val dao = appDb.keyboardAssistsDao
        if (change != null) {
            val old = checkNotNull(snapshot)
            val json = renderJson(NativeCore.KEYBOARD_EDIT, listOf(old, change))
            val next = GSON.fromJsonObject<List<KeyboardAssist>>(json).getOrThrow()
            appDb.runInTransaction {
                check(dao.all == old)
                val removed = old - next.toSet()
                val added = next - old.toSet()
                if (removed.isNotEmpty()) dao.delete(*removed.toTypedArray())
                if (added.isNotEmpty()) dao.insert(*added.toTypedArray())
            }
        }
        val current = dao.all
        snapshot = current
        return current.map { mapOf("type" to it.type, "key" to it.key, "value" to it.value) }
    }
}
