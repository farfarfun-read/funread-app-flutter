package com.farfarfun.funread.data.entities

import com.farfarfun.funread.api.RuleFiles
import com.farfarfun.funread.model.analyzeRule.RuleDataInterface
import com.farfarfun.funread.utils.GSON

interface BaseRssArticle : RuleDataInterface {

    var origin: String
    var link: String

    var variable: String?

    override fun putVariable(key: String, value: String?): Boolean {
        if (super.putVariable(key, value)) {
            variable = GSON.toJson(variableMap)
        }
        return true
    }

    override fun putBigVariable(key: String, value: String?) {
        RuleFiles.putRssVariable(origin, link, key, value)
    }

    override fun getBigVariable(key: String): String? {
        return RuleFiles.getRssVariable(origin, link, key)
    }

}