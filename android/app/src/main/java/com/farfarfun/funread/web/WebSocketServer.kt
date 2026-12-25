package com.farfarfun.funread.web

import fi.iki.elonen.NanoWSD
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.web.socket.*

class WebSocketServer(port: Int) : NanoWSD(port) {

    override fun openWebSocket(handshake: IHTTPSession): WebSocket? {
        WebService.serve()
        if (!HttpServer.isAllowedOrigin(handshake.headers["origin"], handshake.headers["host"])) {
            return null
        }
        return when (handshake.uri) {
            "/bookSourceDebug" -> {
                SourceDebugWebSocket(handshake, rss = false)
            }
            "/rssSourceDebug" -> {
                SourceDebugWebSocket(handshake, rss = true)
            }
            "/searchBook" -> {
                BookSearchWebSocket(handshake)
            }
            else -> null
        }
    }
}
