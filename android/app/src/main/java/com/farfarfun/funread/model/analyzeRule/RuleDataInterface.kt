package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.NativeCore

interface RuleDataInterface {

    val variableMap: HashMap<String, String>

    fun putVariable(key: String, value: String?): Boolean {
        val keyExist = variableMap.contains(key)
        val inline = if (NativeCore.available) NativeCore.inlineVariable(value?.length ?: -1)
            else value != null && value.length < 10000
        if (inline && value != null) {
            putBigVariable(key, null)
            variableMap[key] = value
            return true
        }
        variableMap.remove(key)
        putBigVariable(key, value)
        return keyExist
    }

    fun putBigVariable(key: String, value: String?)

    fun getVariable(key: String): String {
        return variableMap[key] ?: getBigVariable(key) ?: ""
    }

    fun getBigVariable(key: String): String?

}
