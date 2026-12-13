package com.farfarfun.funread.web

import android.graphics.Bitmap
import fi.iki.elonen.NanoHTTPD
import com.farfarfun.funread.api.ReturnData
import com.farfarfun.funread.api.controller.BookController
import com.farfarfun.funread.api.controller.BookSourceController
import com.farfarfun.funread.api.controller.ReplaceRuleController
import com.farfarfun.funread.api.controller.RssSourceController
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.service.WebService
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
        WebService.serve()
        var returnData: ReturnData? = null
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

            when (session.method) {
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
                    val postData = files["postData"]

                    returnData = runBlocking {
                        when (uri) {
                            "/saveBookSource" -> BookSourceController.saveSource(postData)
                            "/saveBookSources" -> BookSourceController.saveSources(postData)
                            "/deleteBookSources" -> BookSourceController.deleteSources(postData)
                            "/saveBook" -> BookController.saveBook(postData)
                            "/deleteBook" -> BookController.deleteBook(postData)
                            "/saveBookProgress" -> BookController.saveBookProgress(postData)
                            "/addLocalBook" -> BookController.addLocalBook(session.parameters, files)
                            "/saveReadConfig" -> BookController.saveWebReadConfig(postData)
                            "/saveRssSource" -> RssSourceController.saveSource(postData)
                            "/saveRssSources" -> RssSourceController.saveSources(postData)
                            "/deleteRssSources" -> RssSourceController.deleteSources(postData)
                            "/saveReplaceRule" -> ReplaceRuleController.saveRule(postData)
                            "/deleteReplaceRule" -> ReplaceRuleController.delete(postData)
                            "/testReplaceRule" -> ReplaceRuleController.testRule(postData)
                            else -> null
                        }
                    }
                }

                Method.GET -> {
                    val parameters = session.parameters

                    returnData = when (uri) {
                        "/getBookSource" -> BookSourceController.getSource(parameters)
                        "/getBookSources" -> BookSourceController.sources
                        "/getBookshelf" -> BookController.bookshelf
                        "/getChapterList" -> BookController.getChapterList(parameters)
                        "/refreshToc" -> BookController.refreshToc(parameters)
                        "/getBookContent" -> BookController.getBookContent(parameters)
                        "/cover" -> BookController.getCover(parameters)
                        "/image" -> BookController.getImg(parameters)
                        "/getReadConfig" -> BookController.getWebReadConfig()
                        "/getRssSource" -> RssSourceController.getSource(parameters)
                        "/getRssSources" -> RssSourceController.sources
                        "/getReplaceRules" -> ReplaceRuleController.allRules
                        else -> null
                    }
                }

                else -> Unit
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
            // Keep Kotlin's Unicode digit semantics on Android URI implementations.
            if (NativeCore.available && originHost.all { it.code < 128 }) {
                return NativeCore.webHostAllowed(originHost.toByteArray(), requestHost.orEmpty().toByteArray())
            }
            return originalHostAllowed(originHost, requestHost)
        }

        internal fun originalHostAllowed(originHost: String, requestHost: String?): Boolean {
            if (!requestHost.isNullOrBlank() && originHost == requestHost) return true
            return isLocalOrLanHost(originHost)
        }

        private fun isLocalOrLanHost(host: String): Boolean {
            if (host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]") {
                return true
            }
            val parts = host.split(".")
            if (parts.size != 4) return false
            val octets = parts.map { it.toIntOrNull() ?: return false }
            if (octets.any { it !in 0..255 }) return false
            return octets[0] == 10 ||
                (octets[0] == 172 && octets[1] in 16..31) ||
                (octets[0] == 192 && octets[1] == 168) ||
                (octets[0] == 169 && octets[1] == 254)
        }
    }

}
