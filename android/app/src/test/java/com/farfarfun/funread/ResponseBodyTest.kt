package com.farfarfun.funread

import com.farfarfun.funread.help.http.DecompressInterceptor
import com.farfarfun.funread.help.http.decodeStream
import com.farfarfun.funread.help.http.decompressed
import com.farfarfun.funread.help.http.text
import com.farfarfun.funread.utils.EncodingDetect
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.publish
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.asResponseBody
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.buffer
import okio.source
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import java.util.zip.GZIPOutputStream

class ResponseBodyTest {
    private val text = "雪😀".repeat(12000).toByteArray()

    @Test
    fun responseCharsetPrefersExplicitThenHeaderThenMetaAndPreservesStandaloneBom() {
        val html = "<HEAD><meta http-equiv='Content-Type' content='text/html; CHARSET=GBK'></HEAD>春"
        val data = html.toByteArray(charset("GBK"))
        val header = "text/html; charset=utf-8".toMediaType()
        assertEquals(html, data.toResponseBody().text())
        assertEquals(html, data.toResponseBody(header).text("GBK"))
        assertEquals(html, ("\uFEFF" + html).toByteArray().toResponseBody(header).text())
        assertEquals("\uFEFF", "\uFEFF".toByteArray().toResponseBody(header).text())
        val pair = "<HEAD><meta charset=GBK></HEAD><head><meta charset=UTF-8></head>"
        assertEquals("UTF-8", EncodingDetect.getHtmlEncode(pair.toByteArray()))
        val plain = "<head>雪</head>".toByteArray()
        assertEquals(EncodingDetect.getEncode(plain), EncodingDetect.getHtmlEncode(plain))
    }

    @Test
    fun partialReadsErrorsAndCancellationPreserveThePreviousFile() {
        val dir = java.nio.file.Files.createTempDirectory("stream").toFile()
        val file = dir.resolve("插图.png")
        try {
            file.writeText("before")
            val stream = object : ByteArrayInputStream(text) {
                var closed = false
                override fun read(b: ByteArray, off: Int, len: Int) = super.read(b, off, minOf(37, len))
                override fun close() { closed = true }
            }
            stream.use {
                file.publish(it)
                check(!stream.closed)
            }
            assertArrayEquals(text, file.readBytes())
            val failure = IOException("interrupted")
            val broken = object : ByteArrayInputStream(text) {
                override fun read(b: ByteArray, off: Int, len: Int): Int =
                    if (pos == 0) super.read(b, off, 5) else throw failure
            }
            assertSame(failure, assertThrows(IOException::class.java) { broken.use { file.publish(it) } })
            val cancel = java.util.concurrent.CancellationException("cancelled")
            var checks = 0
            assertSame(cancel, assertThrows(java.util.concurrent.CancellationException::class.java) {
                text.inputStream().use { input -> file.publish(input) { if (++checks == 3) throw cancel } }
            })
            assertArrayEquals(text, file.readBytes())
            assertEquals(file, dir.listFiles()!!.single())
        } finally {
            dir.deleteRecursively()
        }
    }

    private fun encoded(data: ByteArray, coding: String): ByteArray {
        val bytes = ByteArrayOutputStream()
        if (coding == "gzip") GZIPOutputStream(bytes).use { it.write(data) }
        else {
            val raw = Deflater(6, true)
            try {
                DeflaterOutputStream(bytes, raw).use { it.write(data) }
            } finally {
                raw.end()
            }
        }
        return bytes.toByteArray()
    }

    @Test
    fun transparentlyDecodesOnlyNegotiatedResponses() {
        for (coding in listOf("gzip", "deflate")) {
            val bytes = encoded(text, coding)
            val client = OkHttpClient.Builder().addInterceptor(DecompressInterceptor).addInterceptor { chain ->
                val request = chain.request()
                assertEquals(if (request.header("Range") != null) null else request.header("Override")
                    ?: "gzip, deflate", request.header("Accept-Encoding"))
                Response.Builder().request(request).protocol(Protocol.HTTP_1_1).message("OK").code(200)
                    .header("Content-Encoding", coding.uppercase()).header("Content-Length", bytes.size.toString())
                    .body(bytes.toResponseBody("text/plain".toMediaType())).build()
            }.build()
            val base = Request.Builder().url("https://example.invalid/").build()
            client.newCall(base).execute().use {
                assertNull(it.header("Content-Length"))
                assertNull(it.header("Content-Encoding"))
                assertEquals("text/plain", it.body.contentType().toString())
                assertArrayEquals(text, it.body.bytes())
            }
            for (request in listOf(base.newBuilder().header("Range", "bytes=0-9").build(),
                base.newBuilder().header("Override", "br").header("Accept-Encoding", "br").build())) {
                client.newCall(request).execute().use {
                    assertEquals(coding.uppercase(), it.header("Content-Encoding"))
                    assertSame(it.body, it.body.decompressed())
                    assertArrayEquals(bytes, it.body.bytes())
                }
            }
        }
    }

    @Test
    fun shortReadsConcatenatedMembersTruncationAndEarlyClose() {
        for (coding in listOf("gzip", "deflate")) {
            val data = encoded(text, coding)
            val stream = object : ByteArrayInputStream(if (coding == "gzip") data + data else data) {
                var closed = false
                override fun read(b: ByteArray, off: Int, len: Int) = super.read(b, off, minOf(3, len))
                override fun close() { closed = true }
            }
            val decoded = stream.source().buffer().asResponseBody().decodeStream(coding)
            assertArrayEquals(if (coding == "gzip") text + text else text, decoded.bytes())
            check(stream.closed)
            assertThrows(IOException::class.java) {
                data.copyOf(data.size - 3).toResponseBody().decodeStream(coding).bytes()
            }
            val id = NativeCore.openResponse(data.inputStream(), coding)
            check(id > 0)
            assertEquals(1, NativeCore.readResponse(id, 1)!!.size)
            check(NativeCore.closeDocument(id, null))
            assertNull(NativeCore.readResponse(id, 1))
        }
        val bad = encoded(text, "gzip")
        bad[bad.size - 8] = (bad[bad.size - 8].toInt() xor 1).toByte()
        assertThrows(IOException::class.java) { bad.toResponseBody().decodeStream("gzip").bytes() }
    }

    @Test
    fun upstreamExceptionIsNotAnEndOfStream() {
        val failure = IOException("cancelled")
        val source = object : java.io.InputStream() {
            var closed = false
            override fun read(): Int = throw failure
            override fun close() { closed = true }
        }
        val body = source.source().buffer().asResponseBody().decodeStream("gzip")
        assertSame(failure, assertThrows(IOException::class.java) { body.bytes() })
        check(source.closed)
    }
}
