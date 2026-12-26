package com.farfarfun.funread.api

import com.farfarfun.funread.web.HttpServer
import com.farfarfun.funread.web.WebSocketServer
import com.farfarfun.funread.web.webServiceCommand
import fi.iki.elonen.NanoHTTPD
import java.net.InetAddress

internal class WebSession(
    private val http: (Int) -> NanoHTTPD = ::HttpServer,
    private val socket: (Int) -> NanoHTTPD = ::WebSocketServer
) {
    private var httpListener: NanoHTTPD? = null
    private var socketListener: NanoHTTPD? = null
    @Volatile
    var port: Int? = null
        private set

    fun command(action: String?) = webServiceCommand(action, port != null)

    fun addresses(interfaces: List<InetAddress>): List<String> {
        val active = port ?: return emptyList()
        return interfaces.mapNotNull { address ->
            val host = address.hostAddress ?: return@mapNotNull null
            if (':' in host) "http://[$host]:$active" else "http://$host:$active"
        }
    }

    @Synchronized
    fun start(requested: Int) {
        val next = webServicePort(requested)
        if (port == next) return
        stop()
        try {
            val server = http(next).also { httpListener = it }
            val channel = socket(next + 1).also { socketListener = it }
            server.start()
            channel.start(30_000)
            port = next
        } finally {
            if (port == null) stop()
        }
    }

    @Synchronized
    fun stop() {
        port = null
        val server = httpListener
        val channel = socketListener
        httpListener = null
        socketListener = null
        try {
            server?.stop()
        } finally {
            channel?.stop()
        }
    }
}
