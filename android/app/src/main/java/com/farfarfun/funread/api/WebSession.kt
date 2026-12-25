package com.farfarfun.funread.api

import com.farfarfun.funread.web.HttpServer
import com.farfarfun.funread.web.WebSocketServer
import fi.iki.elonen.NanoHTTPD

internal class WebSession(
    private val http: (Int) -> NanoHTTPD = ::HttpServer,
    private val socket: (Int) -> NanoHTTPD = ::WebSocketServer
) {
    private var listeners = emptyList<NanoHTTPD>()
    var port: Int? = null
        private set

    fun start(requested: Int) {
        val next = webServicePort(requested)
        if (port == next) return
        stop()
        listeners = listOf(http(next), socket(next + 1))
        try {
            listeners[0].start()
            listeners[1].start(30_000)
            port = next
        } finally {
            if (port == null) stop()
        }
    }

    fun stop() {
        port = null
        listeners.forEach { it.stop() }
        listeners = emptyList()
    }
}
