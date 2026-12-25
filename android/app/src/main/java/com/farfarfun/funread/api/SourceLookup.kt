package com.farfarfun.funread.api

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

internal class SourceLookup(private val scope: CoroutineScope, private val running: (Boolean) -> Unit) {
    private val serial = Mutex()
    private var task: Job? = null
    val active get() = synchronized(this) { task?.isActive == true }

    @Synchronized
    fun start(block: suspend CoroutineScope.() -> Unit) {
        val previous = task
        val next = scope.launch(start = CoroutineStart.LAZY) {
            serial.withLock {
                ensureActive()
                block()
            }
        }
        task = next
        previous?.cancel()
        running(true)
        next.invokeOnCompletion {
            synchronized(this) {
                if (task === next) {
                    task = null
                    running(false)
                }
            }
        }
        next.start()
    }

    @Synchronized
    fun stop() {
        task?.cancel()
    }
}
