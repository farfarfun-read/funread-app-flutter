package com.farfarfun.funread.model

import android.annotation.SuppressLint
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.utils.HtmlFormatter
import com.farfarfun.funread.utils.stackTraceStr
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.*

object Debug {
    private class Session(val source: String?, val output: Callback, val job: Job? = null) {
        val start = System.currentTimeMillis()
    }

    // Synchronous rule and JavaScript log calls follow the coroutine across dispatcher hops.
    private val current = ThreadLocal<Session?>()
    var callback: Callback?
        get() = current.get()?.output
        set(value) {
            if (value == null) current.remove() else current.set(Session(null, value))
        }

    internal suspend fun session(source: String, output: Callback, run: suspend () -> Unit) {
        val request = Session(source, output, currentCoroutineContext().job)
        withContext(Dispatchers.IO + current.asContextElement(request)) {
            try {
                run()
            } catch (error: Exception) {
                ensureActive()
                log(source, error.stackTraceStr, state = -1)
            }
        }
    }

    val debugMessageMap = HashMap<String, String>()
    private val debugTimeMap = HashMap<String, Long>()
    @Volatile var isChecking: Boolean = false

    @SuppressLint("ConstantLocale")
    private val debugTimeFormat = SimpleDateFormat("[mm:ss.SSS]", Locale.getDefault())

    @Synchronized
    fun log(
        sourceUrl: String?,
        msg: String = "",
        print: Boolean = true,
        isHtml: Boolean = false,
        showTime: Boolean = true,
        state: Int = 1
    ) {
        current.get()?.let { session ->
            if (session.source != sourceUrl || !print || session.job?.isActive == false) return
            var printMsg = msg
            if (isHtml) {
                printMsg = HtmlFormatter.format(msg)
            }
            if (showTime) {
                val time = debugTimeFormat.format(Date(System.currentTimeMillis() - session.start))
                printMsg = "$time $printMsg"
            }
            session.output.printLog(state, printMsg)
        }
        if (isChecking && sourceUrl != null && (msg).length < 30) {
            var printMsg = msg
            if (isHtml) {
                printMsg = HtmlFormatter.format(msg)
            }
            if (showTime && debugTimeMap[sourceUrl] != null) {
                val time =
                    debugTimeFormat.format(Date(System.currentTimeMillis() - debugTimeMap[sourceUrl]!!))
                printMsg = printMsg.replace(AppPattern.debugMessageSymbolRegex, "")

                debugMessageMap[sourceUrl] = "$time $printMsg"
            }
        }
    }

    @Synchronized
    fun log(msg: String?) {
        log(current.get()?.source, msg ?: "", true)
    }

    @Synchronized
    fun startChecking(source: BookSource) {
        isChecking = true
        debugTimeMap[source.bookSourceUrl] = System.currentTimeMillis()
        debugMessageMap[source.bookSourceUrl] = "${debugTimeFormat.format(Date(0))} 开始校验"
    }

    @Synchronized
    fun finishChecking() {
        isChecking = false
        debugTimeMap.keys.toList().forEach { updateFinalMessage(it, "校验失败") }
    }

    @Synchronized
    fun validationStatus(url: String): Pair<String, Boolean>? =
        debugMessageMap[url]?.takeIf { it.isNotEmpty() }?.let { it to (url in debugTimeMap) }

    @Synchronized
    fun updateFinalMessage(sourceUrl: String, state: String) {
        val start = debugTimeMap.remove(sourceUrl) ?: return
        val elapsed = System.currentTimeMillis() - start
        debugMessageMap[sourceUrl] = "${debugTimeFormat.format(Date(elapsed))} $state"
    }

    fun interface Callback {
        fun printLog(state: Int, msg: String)
    }
}
