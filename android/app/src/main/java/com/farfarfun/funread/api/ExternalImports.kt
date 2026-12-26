package com.farfarfun.funread.api

import android.net.Uri
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.isAbsUrl
import com.google.gson.stream.JsonToken
import java.io.File
import java.io.InputStream
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

// Only the first object's keys select the preview. The import parser validates every row.
internal fun detectRules(input: InputStream): String = input.reader().use { stream ->
    val reader = GSON.newJsonReader(stream)
    if (reader.peek() == JsonToken.BEGIN_ARRAY) reader.beginArray()
    if (reader.peek() != JsonToken.BEGIN_OBJECT) return@use ""
    reader.beginObject()
    val keys = mutableSetOf<String>()
    while (reader.hasNext()) {
        keys.add(reader.nextName())
        reader.skipValue()
    }
    reader.endObject()
    importKind(keys)
}

internal fun externalImport(uri: Uri?): Pair<String, String>? {
    if (uri == null || !uri.isHierarchical) return null
    val source = uri.getQueryParameter("src")?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    val route = importRoute(uri.path, uri.host)
    if (route in listOf("readConfig", "detect") && !source.isAbsUrl()) return null
    // A custom scheme does not grant a local file permission.
    if (source.substringBefore(':').lowercase() in setOf("file", "content", "legado", "funread", "yuedu")) return null
    return route to source
}

internal suspend fun downloadImport(url: String, layout: Boolean, file: File): ReadBookConfig.Config? {
    require(url.isAbsUrl())
    val archive = importResponse(url).use { body ->
        val mime = body.contentType()
        val zip = layout || (mime?.type == "application" && mime.subtype in listOf("zip", "octet-stream"))
        val input = body.byteStream()
        file.outputStream().use { output ->
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            var total = 0L
            while (true) {
                coroutineContext.ensureActive()
                val count = input.read(buffer)
                if (count < 0) break
                total += count
                check(zip || total <= 20L * 1024 * 1024) { "导入文件过大（超过 20MB 限制）" }
                output.write(buffer, 0, count)
            }
            check(total > 0 && (body.contentLength() < 0 || total == body.contentLength())) { "下载文件不完整" }
        }
        zip
    }
    coroutineContext.ensureActive()
    return if (archive) ReadBookConfig.import(file) else null
}

internal fun installLayout(layout: ReadBookConfig.Config) {
    val configs = ReadBookConfig.configList
    val index = configs.indexOfFirst { it.name == layout.name }
    if (index >= 0) configs[index] = layout else configs.add(layout)
    ReadBookConfig.save()
}
