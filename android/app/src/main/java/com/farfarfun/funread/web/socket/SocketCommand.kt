package com.farfarfun.funread.web.socket

import com.farfarfun.funread.help.source.decodeRuleMap

internal data class SocketCommand(val tag: String?, val key: String?)

internal fun socketCommand(payload: String) =
    decodeRuleMap(payload)?.let { SocketCommand(it["tag"], it["key"]) }
