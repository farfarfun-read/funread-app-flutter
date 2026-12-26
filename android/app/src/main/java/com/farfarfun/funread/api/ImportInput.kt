package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.net.Uri
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.http.decompressed
import com.farfarfun.funread.help.http.newCallResponseBody
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.help.http.text
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isJsonArray
import com.farfarfun.funread.utils.isJsonObject
import com.farfarfun.funread.utils.isUri
import com.farfarfun.funread.utils.readText
import com.google.gson.JsonObject
import com.google.gson.stream.JsonToken
import java.io.InputStream
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

internal suspend fun importResponse(address: String) = okHttpClient.newCallResponseBody {
    val suffix = "#requestWithoutUA"
    url(address.removeSuffix(suffix))
    if (address.endsWith(suffix)) header(AppConst.UA_NAME, "null")
}

internal inline fun <reified T : Any> decodeRules(text: String): List<T> =
    if (text.isJsonArray()) GSON.fromJsonArray<T>(text).getOrThrow()
    else listOf(GSON.fromJsonObject<T>(text).getOrThrow())

// Large book-source collections must not also be retained as strings or JSON trees.
internal inline fun <reified T : Any> decodeSourceStream(input: InputStream): List<T> {
    val reader = GSON.newJsonReader(input.reader())
    val array = reader.peek() == JsonToken.BEGIN_ARRAY
    if (array) reader.beginArray()
    val rows = buildList<T> {
        if (array) {
            while (reader.hasNext()) add(requireNotNull(GSON.fromJson<T>(reader, T::class.java)))
        } else {
            add(requireNotNull(GSON.fromJson<T>(reader, T::class.java)))
        }
    }
    if (array) reader.endArray()
    require(reader.peek() == JsonToken.END_DOCUMENT)
    return rows
}

private fun unwrapLink(input: String): String {
    if (input.substringBefore(':').lowercase() !in listOf("funread", "legado", "yuedu")) return input
    val uri = Uri.parse(input)
    return if (uri.isHierarchical) uri.getQueryParameter("src")?.trim().orEmpty() else input
}

internal suspend fun <T : Any> readImport(
    input: String,
    decode: (String) -> List<T>,
    sources: ((InputStream) -> List<T>)?,
    utf8: Boolean,
    streamFile: Boolean = false,
    fetch: suspend (String) -> okhttp3.ResponseBody = ::importResponse
): List<T> {
    var text = input.trim()
    if (sources != null) text = unwrapLink(text)
    // Only the initiating user action may grant access to a local file.
    if (text.isUri()) {
        val uri = Uri.parse(text)
        if (sources != null && streamFile) return uri.inputStream(appCtx).getOrThrow().use(sources)
        text = uri.readText(appCtx).trim()
        if (sources != null) text = unwrapLink(text)
    }
    if (sources != null && text.isJsonObject()) {
        val links = GSON.fromJsonObject<JsonObject>(text).getOrThrow().get("sourceUrls")
        if (links != null) {
            return buildList {
                for (link in links.asJsonArray) {
                    coroutineContext.ensureActive()
                    val url = link.asString.trim()
                    require(url.isAbsUrl())
                    addAll(fetch(url).decompressed().byteStream().use(sources))
                }
            }
        }
    }
    val visited = hashSetOf<String>()
    while (text.isAbsUrl()) {
        coroutineContext.ensureActive()
        if (!visited.add(text)) throw NoStackTraceException("导入地址循环")
        val body = fetch(text).decompressed()
        if (sources != null) return body.byteStream().use(sources)
        text = body.text(if (utf8) "utf-8" else null).trim()
    }
    if (!text.isJsonObject() && !text.isJsonArray()) {
        throw NoStackTraceException(appCtx.getString(R.string.wrong_format))
    }
    return decode(text)
}
