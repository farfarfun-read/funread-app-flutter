package com.farfarfun.funread.help

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.LogUtils
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.Default
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.onTimeout
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import java.util.concurrent.Executors

object DispatchersMonitor {

    private const val TAG = "DispatchersMonitor"

    private val dispatcher by lazy {
        Executors.newSingleThreadExecutor {
            Thread(it, TAG)
        }.asCoroutineDispatcher()
    }

    private var scope: CoroutineScope? = null

    fun init() {
        scope?.coroutineContext?.cancelChildren()
        if (!AppConfig.recordLog) {
            return
        }
        if (scope == null) {
            scope = CoroutineScope(dispatcher)
        }
        monitor(IO)
        monitor(Default)
        monitor(Main)
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun monitor(dispatcher: CoroutineDispatcher) {
        scope?.launch {
            while (isActive) {
                val probeJob = launch {
                    withContext(dispatcher) {
                        delay(3000)
                    }
                }
                select {
                    probeJob.onJoin {}
                    onTimeout(5000) {
                        probeJob.cancel()
                        LogUtils.d(TAG, "Dispatcher $dispatcher is timed out waiting for 5000ms.")
                    }
                }
            }
        }
    }

}
