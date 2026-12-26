package com.farfarfun.funread.help.storage

import com.farfarfun.funread.model.NativeCore
import org.json.JSONObject

internal class BackupPolicy(config: Map<String, Boolean>) {
    private val plan = JSONObject(checkNotNull(NativeCore.backupPlan(
        BackupConfig.ignoreKeys.filter { config[it] == true }.toTypedArray()
    )).decodeToString())
    val ignoreReadConfig = plan.getBoolean("read")
    val ignoreLocalBook = plan.getBoolean("local")
    private val excluded = plan.getJSONArray("excluded").run {
        List(length()) { getString(it) }.toHashSet()
    }

    fun includes(key: String) = key !in excluded
}
