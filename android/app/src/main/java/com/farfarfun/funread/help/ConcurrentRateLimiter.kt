package com.farfarfun.funread.help

import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.delay

class ConcurrentRateLimiter(val source: BaseSource?) {
    internal suspend inline fun <T> withLimit(block: () -> T): T =
        limited({ delay(it) }, block)

    internal inline fun <T> withLimitBlocking(block: () -> T): T =
        limited({ Thread.sleep(it) }, block)

    private inline fun <T> limited(wait: (Long) -> Unit, block: () -> T): T {
        val current = source ?: return block()
        while (true) {
            val rate = current.concurrentRate ?: return block()
            if (rate.isEmpty() || rate == "0") return block()
            val key = current.getKey()
            val millis = NativeCore.sourceWait(key, rate.toCharArray(), System.currentTimeMillis())
            if (millis == -1) return block()
            check(millis >= 0)
            if (millis > 0) {
                wait(millis.toLong())
                continue
            }
            try {
                return block()
            } finally {
                check(NativeCore.sourceWait(key, null, 0) == 0)
            }
        }
    }
}
