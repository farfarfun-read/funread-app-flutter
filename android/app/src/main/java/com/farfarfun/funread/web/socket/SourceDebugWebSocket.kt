package com.farfarfun.funread.web.socket

import com.farfarfun.funread.R
import com.farfarfun.funread.api.debugBook
import com.farfarfun.funread.api.debugFeed
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.editedRssSource
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.utils.isJson
import com.farfarfun.funread.utils.printOnDebug
import fi.iki.elonen.NanoHTTPD
import fi.iki.elonen.NanoWSD
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import splitties.init.appCtx

class SourceDebugWebSocket(handshake: NanoHTTPD.IHTTPSession, private val rss: Boolean) :
    NanoWSD.WebSocket(handshake), CoroutineScope by MainScope() {

    private var request: Job? = null
    private val writer = IO.limitedParallelism(1)

    override fun onOpen() {
        launch(IO) {
            runCatching {
                while (isOpen) {
                    ping("ping".toByteArray())
                    delay(30000)
                }
            }
        }
    }

    override fun onClose(code: NanoWSD.WebSocketFrame.CloseCode, reason: String, initiatedByRemote: Boolean) {
        cancel()
    }

    override fun onPong(pong: NanoWSD.WebSocketFrame) = Unit

    override fun onException(exception: IOException) = cancel()

    override fun onMessage(message: NanoWSD.WebSocketFrame) {
        request?.cancel()
        request = launch(IO) {
            // Queue terminal frames behind earlier logs, within this request's lifetime.
            val output = Debug.Callback { state, msg ->
                if (state != 10 && state != 20 && state != 30 && state != 40) launch(writer) sendFrame@{
                    if (!isOpen) return@sendFrame
                    runCatching {
                        send(msg)
                        if (state == -1 || state == 1000) {
                            close(NanoWSD.WebSocketFrame.CloseCode.NormalClosure, "调试结束", false)
                        }
                    }.onFailure { it.printOnDebug() }
                }
            }
            try {
                val text = message.textPayload
                val command = if (text.isJson()) socketCommand(text) else null
                val tag = command?.tag
                val key = command?.key
                when {
                    command == null -> output.printLog(-1, "数据必须为Json格式")
                    tag.isNullOrBlank() || !rss && key.isNullOrBlank() ->
                        output.printLog(-1, appCtx.getString(R.string.cannot_empty))
                    rss -> {
                        val source = editedRssSource(tag)
                        if (source == null) output.printLog(-1, appCtx.getString(R.string.error_no_source))
                        else debugFeed(source, output)
                    }
                    else -> {
                        val source = editedBookSource(tag)
                        if (source == null) output.printLog(-1, appCtx.getString(R.string.error_no_source))
                        else debugBook(source, checkNotNull(key), output)
                    }
                }
            } catch (error: Exception) {
                ensureActive()
                error.printOnDebug()
                output.printLog(-1, appCtx.getString(R.string.error_no_source))
            }
        }
    }
}
