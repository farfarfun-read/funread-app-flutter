package com.farfarfun.funread.model.analyzeRule

interface RuleDataInterface {

    val variableMap: HashMap<String, String>

    fun putVariable(key: String, value: String?): Boolean {
        val keyExist = variableMap.contains(key)
        if (value != null && inlineVariable(value.length)) {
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
