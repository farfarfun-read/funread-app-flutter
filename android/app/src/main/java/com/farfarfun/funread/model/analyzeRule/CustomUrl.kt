package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.utils.GSON

@Suppress("unused")
class CustomUrl(url: String) {

    private val mUrl: String
    private val attribute = hashMapOf<String, Any>()

    init {
        val (address, attr) = AnalyzeUrl.splitOptions(url)
        mUrl = address
        if (attr != null) {
            ruleAttributes(attr)?.let {
                attribute.putAll(it)
            }
        }
    }

    fun putAttribute(key: String, value: Any?): CustomUrl {
        if (value == null) {
            attribute.remove(key)
        } else {
            attribute[key] = value
        }
        return this
    }

    fun getUrl(): String {
        return mUrl
    }

    fun getAttr(): Map<String, Any> {
        return attribute
    }

    override fun toString(): String {
        if (attribute.isEmpty()) {
            return mUrl
        }
        return mUrl + "," + GSON.toJson(attribute)
    }

}
