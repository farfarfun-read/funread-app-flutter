package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.http.newCallStrResponse
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.help.storage.ImportOldData
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.jsonPath
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal enum class EditorKind { Book, Rss, Tts }
internal enum class EditorInput { Invalid, Url, Object, Array, OldObject, OldArray }

private fun invalidInput(): Nothing = throw NoStackTraceException("格式不对")

internal suspend fun importBookDraft(
    input: String,
    fetch: suspend (String) -> String = { address ->
        okHttpClient.newCallStrResponse { url(address) }.body ?: invalidInput()
    }
): BookSource {
    val visited = hashSetOf<String>()
    var text = input
    while (true) {
        currentCoroutineContext().ensureActive()
        when (editorInput(EditorKind.Book, text)) {
            EditorInput.Url -> {
                if (!visited.add(text)) throw NoStackTraceException("书源导入地址循环")
                text = fetch(text)
            }
            EditorInput.Object -> return GSON.fromJsonObject<BookSource>(text).getOrThrow()
            EditorInput.Array -> return GSON.fromJsonArray<BookSource>(text).getOrThrow().firstOrNull() ?: invalidInput()
            EditorInput.OldObject -> return ImportOldData.fromOldBookSource(jsonPath.parse(text))
            EditorInput.OldArray -> {
                val items: List<Map<String, Any>> = jsonPath.parse(text).read("$")
                return ImportOldData.fromOldBookSource(jsonPath.parse(items.firstOrNull() ?: invalidInput()))
            }
            EditorInput.Invalid -> invalidInput()
        }
    }
}

internal fun importRssDraft(input: String): RssSource {
    if (editorInput(EditorKind.Rss, input) != EditorInput.Object) invalidInput()
    return GSON.fromJsonObject<RssSource>(input.trim()).getOrThrow()
}

internal fun importTtsDraft(input: String): HttpTTS = when (editorInput(EditorKind.Tts, input)) {
    EditorInput.Object -> HttpTTS.fromJson(input.trim()).getOrThrow()
    EditorInput.Array -> HttpTTS.fromJsonArray(input.trim()).getOrThrow().firstOrNull() ?: invalidInput()
    else -> invalidInput()
}
