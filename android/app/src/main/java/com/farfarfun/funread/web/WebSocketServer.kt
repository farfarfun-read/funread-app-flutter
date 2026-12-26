package com.farfarfun.funread.web

import fi.iki.elonen.NanoWSD
import com.farfarfun.funread.web.socket.ServiceSocket

class WebSocketServer(port: Int) : NanoWSD(port) {

    override fun openWebSocket(handshake: IHTTPSession): WebSocket? {
        if (!HttpServer.isAllowedOrigin(handshake.headers["origin"], handshake.headers["host"])) {
            return null
        }
        val endpoint = webEndpoint("WS", handshake.uri) ?: return null
        return ServiceSocket(handshake, endpoint)
    }
}
