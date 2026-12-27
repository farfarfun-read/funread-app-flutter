package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RuleSub

internal fun currentSubscription(before: RuleSub): RuleSub {
    val row = appDb.ruleSubDao.get(before.id)
    check(row != null && row.name == before.name && row.url == before.url && row.type == before.type) {
        "规则订阅已变更，请重新打开"
    }
    return row
}

internal fun saveSubscription(before: RuleSub?, name: String, url: String, type: Int): Long =
    appDb.changeRules("saveSubscription", before, name, url, type, System.currentTimeMillis(),
        appCtx.getString(R.string.url_already)).getLong(0)

internal fun deleteSubscription(before: RuleSub) {
    appDb.changeRules("deleteSubscription", before)
}

internal fun moveSubscription(ids: List<Long>, id: Long, target: Long) {
    appDb.changeRules("moveSubscription", ids, id, target)
}
