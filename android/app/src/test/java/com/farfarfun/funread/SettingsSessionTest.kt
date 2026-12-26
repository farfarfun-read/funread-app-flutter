package com.farfarfun.funread

import com.farfarfun.funread.api.WebSession
import com.farfarfun.funread.api.numberBounds
import com.farfarfun.funread.api.webServicePort
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.model.NativeCore
import fi.iki.elonen.NanoHTTPD
import java.io.IOException
import java.net.InetAddress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test

class SettingsSessionTest {
    @Test
    fun numericLimitsKeepStoredPortsSeparateFromPickerLimits() {
        assumeTrue(NativeCore.available)
        assertEquals(0..9999, numberBounds(PreferKey.pageTouchSlop))
        assertEquals(0..9999, numberBounds(PreferKey.preDownloadNum))
        assertEquals(1..999, numberBounds(PreferKey.threadCount))
        assertEquals(1024..60000, numberBounds(PreferKey.webPort))
        assertEquals(1..1024, numberBounds(PreferKey.bitmapCacheSize))
        assertEquals(0..999, numberBounds(PreferKey.imageRetainNum))
        assertEquals(10..Int.MAX_VALUE, numberBounds(PreferKey.sourceEditMaxLine))
        assertNull(numberBounds(PreferKey.webService))
        assertEquals(65530, webServicePort(65530))
        assertEquals(1122, webServicePort(65531))
        assertEquals(1122, webServicePort(1023))
    }

    @Test
    fun bothPortsAreReleasedOnFailedRebindAndRepeatedStop() {
        assumeTrue(NativeCore.available)
        val events = mutableListOf<Int>()
        fun listener(port: Int) = object : NanoHTTPD(port) {
            override fun start(timeout: Int, daemon: Boolean) {
                events.add(port)
                if (port == 3001) throw IOException("busy")
            }
            override fun stop() { events.add(-port) }
        }
        val session = WebSession(::listener, ::listener)
        val hosts = listOf(InetAddress.getByName("127.0.0.1"), InetAddress.getByName("::1"))
        assertEquals(emptyList<String>(), session.addresses(hosts))
        assertEquals(1, session.command(null))
        assertEquals(0, session.command("copyHostAddress"))
        session.start(2000)
        session.start(2000)
        assertEquals(2000, session.port)
        assertEquals(2, session.command("copyHostAddress"))
        assertEquals(0, session.command("stop"))
        assertEquals(listOf("http://127.0.0.1:2000", "http://[${hosts.last().hostAddress}]:2000"),
            session.addresses(hosts))
        try {
            session.start(3000)
            fail("expected a busy socket")
        } catch (_: IOException) {
            assertNull(session.port)
            assertEquals(emptyList<String>(), session.addresses(hosts))
            assertEquals(0, session.command("copyHostAddress"))
        }
        session.start(4000)
        session.stop()
        session.stop()
        assertNull(session.port)
        assertEquals(listOf(2000, 2001, -2000, -2001, 3000, 3001, -3000, -3001,
            4000, 4001, -4000, -4001), events)
    }
}
