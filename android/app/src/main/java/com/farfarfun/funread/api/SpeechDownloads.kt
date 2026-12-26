package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.printOnDebug
import com.script.ScriptException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import okhttp3.Response
import org.mozilla.javascript.WrappedException
import java.io.File
import java.io.InputStream
import java.net.ConnectException
import java.net.SocketTimeoutException
import java.util.concurrent.atomic.AtomicInteger

// The player advances independently while HTTP synthesis is still in progress.
internal fun List<String>.speechParts(start: Int, offset: Int) = sequence {
    for (index in start until size) {
        val text = get(index)
        yield(if (index == start) text.drop(offset.coerceAtLeast(0)) else text)
    }
}

internal class SpeechDownloads(
    private val audio: SpeechAudio,
    private val folder: File,
    private val silence: () -> InputStream
) {
    private val downloadErrorNo = AtomicInteger()

    fun key(text: String, title: String) = audio.cacheName(text, title)

    suspend fun stream(text: String) = request(speechText(text)) ?: silence()

    suspend fun file(text: String, title: String): File {
        val file = File(folder, key(text, title) + ".mp3")
        if (file.isFile && file.length() > 0) return file
        val response = request(speechText(text))
        if (response == null) {
            // A transient synthesis failure must not replace a paragraph's cached audio with silence.
            val fallback = File(folder, "silent.mp3")
            if (!fallback.isFile || fallback.length() == 0L) fallback.saveSpeech(silence())
            return fallback
        }
        file.saveSpeech(response)
        return file
    }

    private suspend fun request(speakText: String): InputStream? {
        if (speakText.isEmpty()) return null
        val httpTts = audio.engine
        while (true) {
            currentCoroutineContext().ensureActive()
            var pending: Response? = null
            try {
                val analyzeUrl = AnalyzeUrl(
                    httpTts.url,
                    speakText = speakText,
                    speakSpeed = audio.speed,
                    source = httpTts,
                    readTimeout = 300 * 1000L,
                    coroutineContext = currentCoroutineContext()
                )
                var response = analyzeUrl.getResponseAwait().also { pending = it }
                currentCoroutineContext().ensureActive()
                val checkJs = httpTts.loginCheckJs
                if (checkJs?.isNotBlank() == true) {
                    val checked = analyzeUrl.evalJS(checkJs, response) as Response
                    if (checked.body !== response.body) response.close()
                    response = checked.also { pending = it }
                }
                response.headers["Content-Type"]?.let { contentType ->
                    val contentType = contentType.substringBefore(";")
                    val ct = httpTts.contentType
                    if (contentType == "application/json" || contentType.startsWith("text/")) {
                        throw NoStackTraceException(response.body.string())
                    } else if (ct?.isNotBlank() == true) {
                        if (!contentType.matches(ct.toRegex())) {
                            throw NoStackTraceException(
                                "TTS服务器返回错误：" + response.body.string()
                            )
                        }
                    }
                }
                currentCoroutineContext().ensureActive()
                response.body.byteStream().let { stream ->
                    pending = null
                    downloadErrorNo.set(0)
                    return stream
                }
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                when (e) {
                    is CancellationException, is InterruptedException -> throw e
                    is ScriptException, is WrappedException -> {
                        AppLog.put("js错误\n${e.localizedMessage}", e, true)
                        e.printOnDebug()
                        throw e
                    }
                }
                val network = e is SocketTimeoutException || e is ConnectException
                if (!network) {
                    AppLog.put("tts下载错误\n${e.localizedMessage}", e)
                    e.printOnDebug()
                }
                when (speechFailure(downloadErrorNo.incrementAndGet(), playback = false, network = network)) {
                    SpeechRecovery.RETRY -> continue
                    SpeechRecovery.SILENCE -> {
                        AppLog.put("TTS下载音频出错，使用无声音频代替。")
                        return null
                    }
                    else -> {
                        val msg = if (network) "tts超时或连接错误超过5次\n${e.localizedMessage}"
                            else "TTS服务器连续5次错误，已暂停阅读。"
                        AppLog.put(msg, e, true)
                        throw e
                    }
                }
            } finally {
                pending?.close()
            }
        }
    }

    companion object {
        fun trim(folder: File, title: String?) {
            val keep = MD5Utils.md5Encode16(title.orEmpty()) + "_"
            val cutoff = System.currentTimeMillis() - 600_000L
            folder.listFiles()?.forEach { file ->
                if (file.isFile && !file.name.startsWith(keep) && file.lastModified() < cutoff &&
                    (file.extension == "mp3" || file.extension == "tmp")) file.delete()
            }
        }
    }
}
