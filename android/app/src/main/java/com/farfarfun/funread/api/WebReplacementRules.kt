package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.replace

// Unlike source lists, v1.3.1 returns the serialized list inside the JSON data field.
internal fun webReplacementRules() = ReturnData().setData(GSON.toJson(appDb.replaceRuleDao.all))

internal fun writeWebRule(body: String?, delete: Boolean): ReturnData {
    val result = ReturnData()
    if (body == null) return result.setErrorMsg("数据不能为空")
    val rule = GSON.fromJsonObject<ReplaceRule>(body).getOrNull() ?: return result.setErrorMsg("格式不对")
    val dao = appDb.replaceRuleDao
    if (delete) {
        dao.delete(rule)
    } else {
        appDb.runInTransaction {
            if (rule.order == Int.MIN_VALUE) rule.order = dao.maxOrder + 1
            dao.insert(rule)
        }
    }
    ContentRules.invalidate()
    return result.setData("")
}

internal fun previewWebRule(body: String?): ReturnData {
    val result = ReturnData()
    if (body == null) return result.setErrorMsg("数据不能为空")
    val fields = GSON.fromJsonObject<Map<String, *>>(body).getOrNull() ?: return result.setErrorMsg("格式不对")
    val input = fields["rule"] ?: return result.setErrorMsg("格式不对")
    val json = if (input is String) input else GSON.toJson(input)
    val rule = GSON.fromJsonObject<ReplaceRule>(json).getOrNull() ?: return result.setErrorMsg("格式不对")
    if (rule.pattern.isEmpty()) return result.setErrorMsg("替换规则不能为空")
    val text = fields["text"]?.toString() ?: return result.setErrorMsg("测试文本不能为空")
    return try {
        val output = if (rule.isRegex) {
            text.replace(rule.pattern.toRegex(), rule.replacement, rule.getValidTimeoutMillisecond())
        } else {
            rule.replaceLiteral(text)
        }
        result.setData(output)
    } catch (error: Exception) {
        result.setErrorMsg(error.localizedMessage ?: "规则测试失败")
    }
}
