package com.farfarfun.funread

import com.farfarfun.funread.api.WebSession
import com.farfarfun.funread.api.numberBounds
import com.farfarfun.funread.api.webServicePort
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.web.WebListener
import com.farfarfun.funread.model.NativeCore
import java.nio.file.Files
import java.net.Socket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import java.io.IOException
import java.net.InetAddress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test

class SettingsSessionTest {
    @Test
    fun numericLimitsKeepStoredPortsSeparateFromPickerLimits() {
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
    fun rustListenerBindsExclusivelyAndCancelsJobsOnShutdown() {
        val temp = Files.createTempDirectory("web-session").toFile()
        val requestStarted = CountDownLatch(1)
        val cancelled = CountDownLatch(1)
        val bridge = object {
            @Suppress("unused", "UNUSED_PARAMETER")
            fun request(id: Long, method: String, path: String, fields: String, data: ByteArray, upload: String?) {
                if (method == "GET" && path == "/getReadConfig") requestStarted.countDown()
            }
            @Suppress("unused", "UNUSED_PARAMETER")
            fun cancel(id: Long) { cancelled.countDown() }
        }
        fun start(port: Int) = NativeCore.lanStart(port, false, temp.absolutePath, bridge)
        val port = start(0)
        try {
            assertThrows(IOException::class.java) { start(port) }
            Socket("127.0.0.1", port).use { client ->
                client.soTimeout = 5000
                client.getOutputStream().write("GET /getReadConfig HTTP/1.1\r\nHost: localhost\r\n\r\n".toByteArray())
                assertTrue(requestStarted.await(5, TimeUnit.SECONDS))
                NativeCore.lanStop(port)
                assertTrue(cancelled.await(5, TimeUnit.SECONDS))
                assertEquals(-1, client.getInputStream().read())
            }
            assertEquals(port, start(port))
        } finally {
            NativeCore.lanStop(port)
            temp.deleteRecursively()
        }
    }

    @Test
    fun bothPortsAreReleasedOnFailedRebindAndRepeatedStop() {
        val events = mutableListOf<Int>()
        fun listener(port: Int) = object : WebListener {
            override fun start(): Int {
                events.add(port)
                if (port == 3001) throw IOException("busy")
                return port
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
