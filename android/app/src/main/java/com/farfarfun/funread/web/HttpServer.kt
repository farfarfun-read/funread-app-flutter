package com.farfarfun.funread.web

import android.graphics.Bitmap
import fi.iki.elonen.NanoHTTPD
import com.farfarfun.funread.api.webRead
import com.farfarfun.funread.api.webWrite
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.web.utils.AssetsWeb
import kotlinx.coroutines.runBlocking
import okio.Pipe
import okio.buffer
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.net.URI

class HttpServer(port: Int) : NanoHTTPD(port) {
    private val assetsWeb = AssetsWeb("web")

    override fun serve(session: IHTTPSession): Response {
        val ct = ContentType(session.headers["content-type"]).tryUTF8()
        session.headers["content-type"] = ct.contentTypeHeader
        var uri = session.uri
        val origin = session.headers["origin"]
        val hostHeader = session.headers["host"]
        val originAllowed = isAllowedOrigin(origin, hostHeader)

        val startAt = System.currentTimeMillis()
        LogUtils.d(TAG) {
            "${session.method.name} - $uri - ${session.queryParameterString} - Start($startAt)"
        }

        try {
            if (!originAllowed) {
                return newFixedLengthResponse(
                    Response.Status.FORBIDDEN,
                    "text/plain; charset=utf-8",
                    "Forbidden origin"
                ).apply {
                    addHeader("X-Content-Type-Options", "nosniff")
                }
            }

            val returnData = when (session.method) {
                Method.OPTIONS -> {
                    val response = newFixedLengthResponse(
                        Response.Status.NO_CONTENT,
                        "text/plain; charset=utf-8",
                        ""
                    )
                    response.addHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
                    response.addHeader("Access-Control-Allow-Headers", "content-type")
                    if (!origin.isNullOrBlank()) {
                        response.addHeader("Access-Control-Allow-Origin", origin)
                        response.addHeader("Vary", "Origin")
                    }
                    response.addHeader("Access-Control-Max-Age", "3600")
                    return response
                }

                Method.POST -> {
                    val files = HashMap<String, String>()
                    session.parseBody(files)
                    runBlocking { webWrite(uri, files["postData"], session.parameters, files) }
                }
                Method.GET -> runBlocking { webRead(uri, session.parameters) }
                else -> null
            }

            if (returnData == null) {
                if (uri.endsWith("/"))
                    uri += "index.html"
                return assetsWeb.getResponse(uri).apply {
                    addHeader("X-Content-Type-Options", "nosniff")
                }
            }

            val response = if (returnData.data is Bitmap) {
                val outputStream = ByteArrayOutputStream()
                (returnData.data as Bitmap).compress(Bitmap.CompressFormat.PNG, 100, outputStream)
                val byteArray = outputStream.toByteArray()
                outputStream.close()
                val inputStream = ByteArrayInputStream(byteArray)
                newFixedLengthResponse(
                    Response.Status.OK,
                    "image/png",
                    inputStream,
                    byteArray.size.toLong()
                )
            } else {
                val data = returnData.data
                if (data is List<*> && data.size > 3000) {
                    val pipe = Pipe(16 * 1024)
                    Coroutine.async {
                        pipe.sink.buffer().outputStream().bufferedWriter(Charsets.UTF_8).use {
                            GSON.toJson(returnData, it)
                        }
                    }
                    newChunkedResponse(
                        Response.Status.OK,
                        "application/json; charset=utf-8",
                        pipe.source.buffer().inputStream()
                    )
                } else {
                    newFixedLengthResponse(
                        Response.Status.OK,
                        "application/json; charset=utf-8",
                        GSON.toJson(returnData)
                    )
                }
            }
            response.addHeader("X-Content-Type-Options", "nosniff")
            response.addHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            if (!origin.isNullOrBlank()) {
                response.addHeader("Access-Control-Allow-Origin", origin)
                response.addHeader("Vary", "Origin")
            }
            LogUtils.d(TAG) {
                "${session.method.name} - $uri - ${session.queryParameterString} - End($startAt)"
            }
            return response
        } catch (e: FileNotFoundException) {
            return newFixedLengthResponse(
                Response.Status.NOT_FOUND,
                "text/plain; charset=utf-8",
                "Not Found"
            )
        } catch (e: SecurityException) {
            return newFixedLengthResponse(
                Response.Status.FORBIDDEN,
                "text/plain; charset=utf-8",
                e.localizedMessage ?: "Forbidden"
            )
        } catch (e: Exception) {
            LogUtils.d(TAG) {
                "${session.method.name} - $uri - ${session.queryParameterString} - Error End($startAt)\n$e\n${e.stackTraceStr}"
            }
            return newFixedLengthResponse(
                Response.Status.INTERNAL_ERROR,
                "text/plain; charset=utf-8",
                e.localizedMessage ?: "Internal Server Error"
            )
        }

    }

    companion object {
        private const val TAG = "HttpServer"

        internal fun isAllowedOrigin(origin: String?, hostHeader: String?): Boolean {
            if (origin.isNullOrBlank()) return true
            val parsed = runCatching { URI(origin) }.getOrNull() ?: return false
            val scheme = parsed.scheme?.lowercase() ?: return false
            if (scheme != "http" && scheme != "https") return false
            val originHost = parsed.host?.lowercase() ?: return false
            val requestHost = hostHeader
                ?.trim()
                ?.let { raw ->
                    if (raw.startsWith("[")) {
                        raw.substringBefore("]") + "]"
                    } else {
                        raw.substringBefore(":")
                    }
                }
                ?.lowercase()
            return hostAllowed(originHost, requestHost)
        }
    }
}
