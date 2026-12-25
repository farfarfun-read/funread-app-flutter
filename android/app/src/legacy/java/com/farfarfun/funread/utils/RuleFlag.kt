package com.farfarfun.funread.utils

internal fun String.ruleFlag(nullIsTrue: Boolean): Boolean {
    if (isBlank() || this == "null") {
        return nullIsTrue
    }
    return !this.trim().matches("(?i)^(false|no|not|0)$".toRegex())
}
