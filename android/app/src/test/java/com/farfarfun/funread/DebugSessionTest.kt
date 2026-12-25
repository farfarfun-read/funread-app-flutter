package com.farfarfun.funread

import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.rssDebugStep
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DebugSessionTest {
    @Test
    fun concurrentRequestsForOneSourceKeepTheirOwnLogs() = runBlocking {
        withTimeout(5000) {
            val first = mutableListOf<String>()
            val second = mutableListOf<String>()
            val started = CompletableDeferred<Unit>()
            val pending = launch {
                Debug.session("same", Debug.Callback { _, text -> first.add(text) }) {
                    Debug.log("same", "first", showTime = false)
                    started.complete(Unit)
                    try {
                        awaitCancellation()
                    } finally {
                        Debug.log("same", "late", showTime = false)
                    }
                }
            }
            started.await()
            Debug.session("same", Debug.Callback { _, text -> second.add(text) }) {
                Debug.log("other", "foreign", showTime = false)
                pending.cancelAndJoin()
                withContext(Dispatchers.Default) {
                    Debug.log("same", "second", showTime = false)
                }
            }
            assertEquals(listOf("first"), first)
            assertEquals(listOf("second"), second)
            assertNull(Debug.callback)
        }
    }

    @Test
    fun feedStagesMatchTheOriginalBranchOrder() {
        for (mask in 0..15) {
            val empty = mask and 1 != 0
            val articles = mask and 2 != 0
            val description = mask and 4 != 0
            val content = mask and 8 != 0
            val expected = when {
                empty -> 0
                !articles || description -> 1
                !content -> 2
                else -> 3
            }
            assertEquals(expected, rssDebugStep(empty, articles, description, content))
        }
    }
}
