package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.web.LanServer
import fi.iki.elonen.NanoHTTPD

internal class FixtureListener(private val sockets: Boolean) {
    private val original = InstrumentationRegistry.getArguments().getString("phase") in
        setOf("original", "repeat", "warm")
    private var server: Any? = null
    var listeningPort = 0
        private set

    fun start() {
        if (original) {
            val name = if (sockets) "WebSocketServer" else "HttpServer"
            val listener = Class.forName("com.farfarfun.funread.web.$name")
                .getConstructor(Int::class.java).newInstance(0) as NanoHTTPD
            server = listener
            listener.start()
            listeningPort = listener.listeningPort
        } else {
            val listener = LanServer(0, sockets)
            server = listener
            listeningPort = listener.start()
        }
        check(listeningPort > 0)
    }

    fun stop() {
        val listener = server ?: return
        if (original) (listener as NanoHTTPD).stop() else (listener as LanServer).stop()
    }
}
