package com.farfarfun.funread.api

import com.farfarfun.funread.exception.NoStackTraceException
import kotlinx.coroutines.ensureActive
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.coroutines.CoroutineContext

// Scripts wait synchronously, while the two UI surfaces complete their own request on the main thread.
internal object SourceVerification {
    private class Request(val origin: String) {
        val id = UUID.randomUUID().toString()
        val reply = ArrayBlockingQueue<String>(1)
    }

    @Volatile private var pending: Request? = null

    @Synchronized
    fun await(origin: String, context: CoroutineContext, launch: (String) -> Unit): String {
        context.ensureActive()
        val request = Request(origin)
        pending = request
        try {
            launch(request.id)
            while (true) {
                context.ensureActive()
                val result = request.reply.poll(500, TimeUnit.MILLISECONDS) ?: continue
                context.ensureActive()
                if (result.isBlank()) throw NoStackTraceException("验证结果为空")
                return result
            }
        } finally {
            pending = null
        }
    }

    fun answer(id: String?, value: String) {
        val request = pending ?: return
        if (id == request.id) request.reply.offer(value)
    }

    fun cancel(origin: String) {
        pending?.takeIf { it.origin == origin }?.reply?.offer("")
    }

    fun result(origin: String) = pending?.takeIf { it.origin == origin }?.reply?.peek()
}
