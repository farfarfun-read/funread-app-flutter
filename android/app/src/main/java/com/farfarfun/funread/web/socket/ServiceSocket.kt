package com.farfarfun.funread.web.socket

import com.farfarfun.funread.api.webSocketRequest
import com.farfarfun.funread.utils.printOnDebug
import fi.iki.elonen.NanoHTTPD
import fi.iki.elonen.NanoWSD
import fi.iki.elonen.NanoWSD.WebSocketFrame
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.IOException

internal class ServiceSocket(handshake: NanoHTTPD.IHTTPSession, private val endpoint: String) :
    NanoWSD.WebSocket(handshake) {

    private val connection = CoroutineScope(SupervisorJob() + IO)
    private val writer = IO.limitedParallelism(1)
    private var request: Job? = null

    override fun onOpen() {
        connection.launch(writer) {
            try {
                while (isOpen) {
                    ping("ping".toByteArray())
                    delay(30_000)
                }
            } catch (error: IOException) {
                onException(error)
            }
        }
    }

    override fun onClose(code: WebSocketFrame.CloseCode, reason: String, initiatedByRemote: Boolean) {
        connection.cancel()
    }

    override fun onException(exception: IOException) {
        connection.cancel()
    }

    override fun onPong(pong: WebSocketFrame) = Unit

    override fun onMessage(message: WebSocketFrame) {
        request?.cancel()
        request = connection.launch {
            webSocketRequest(endpoint, message.textPayload.orEmpty()) { text, reason ->
                // Queue data and close together. Replacing a request cancels its queued frames too.
                launch(writer) frame@{
                    if (!isOpen) return@frame
                    try {
                        if (text != null) send(text)
                        if (reason != null) {
                            // A close control frame has 125 bytes including the two-byte status.
                            val detail = reason.takeIf { it.toByteArray().size <= 123 } ?: "Search finish"
                            close(WebSocketFrame.CloseCode.NormalClosure, detail, false)
                        }
                    } catch (error: IOException) {
                        error.printOnDebug()
                        onException(error)
                    }
                }
            }
        }
    }
}
