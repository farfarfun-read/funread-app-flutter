package com.farfarfun.funread.help.glide.progress

import androidx.annotation.MainThread
import com.farfarfun.funread.api.mangaDownload
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl

// Glide targets and ProgressResponseBody both dispatch on the main thread.
object ProgressManager {
    private val listeners = mutableMapOf<String, MutableSet<OnProgressListener>>()

    val LISTENER = object : ProgressResponseBody.InternalProgressListener {
        @MainThread
        override fun onProgress(url: String, bytesRead: Long, totalBytes: Long, isComplete: Boolean) {
            val targets = listeners[url]?.toList() ?: return
            val percentage = mangaDownload(bytesRead, totalBytes, isComplete)
            for (target in targets) target(isComplete, percentage, bytesRead, totalBytes)
        }
    }

    @MainThread
    fun subscribe(url: String, listener: OnProgressListener): () -> Unit {
        val key = AnalyzeUrl.splitOptions(url).first
        val targets = listeners.getOrPut(key) { mutableSetOf() }
        targets.add(listener)
        listener(false, 0, 0, 0)
        return {
            if (targets.remove(listener) && targets.isEmpty()) listeners.remove(key)
        }
    }
}
