package com.farfarfun.funread.api

import android.app.DownloadManager
import android.net.Uri
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

internal data class DownloadFile(val url: String, val name: String)

private val literalPercent = Regex("%(?![a-fA-F0-9]{2})")

// Keep the displayed name verbatim. Only decode escapes to check for hidden delimiters.
internal fun downloadFile(url: String?, name: String?): DownloadFile? {
    if (url == null || name == null || name.length !in 1..255 || url.any { it.isISOControl() }) return null
    if (Uri.parse(url).host.isNullOrBlank()) return null
    val target = url.toHttpUrlOrNull()?.newBuilder()?.fragment(null)?.build() ?: return null
    var candidate: String = name
    while (true) {
        if (!validDownloadName(candidate)) return null
        if ('%' !in candidate) break
        val decoded = Uri.decode(literalPercent.replace(candidate, "%25"))
        if (decoded.length >= candidate.length) break
        candidate = decoded
    }
    return DownloadFile(target.toString(), name)
}

internal enum class DownloadPhase(val active: Boolean = false) {
    PENDING(true), RUNNING(true), PAUSED(true), SUCCESS, FAILED, CANCEL
}

internal data class DownloadState(val phase: DownloadPhase, val percent: Int = -1)

internal data class DownloadRow(
    val file: DownloadFile,
    val status: Int = DownloadManager.STATUS_PENDING,
    val received: Long = 0,
    val total: Long = -1
)

internal data class DownloadEvent(
    val id: Long, val file: DownloadFile?, val state: DownloadState, val uri: Uri? = null
)

internal data class DownloadResult(
    val events: List<DownloadEvent>,
    val active: Boolean,
    val duplicate: Boolean = false,
    val error: Exception? = null
)

internal interface DownloadStore {
    fun restoreIds(): Set<Long>
    fun saveIds(ids: Set<Long>)
    fun query(ids: Set<Long>): Map<Long, DownloadRow>
    fun enqueue(file: DownloadFile): Long
    fun remove(id: Long)
    fun fileUri(id: Long): Uri?
}

// Called from a single IO consumer. Only in-flight IDs are durable, URLs stay in DownloadManager.
internal class DownloadQueue(private val store: DownloadStore) {
    private val ids by lazy { store.restoreIds().toMutableSet() }
    private var queryFailures = 0

    fun update(request: DownloadFile? = null, cancel: Long? = null): DownloadResult {
        val rows = try {
            if (ids.isEmpty()) emptyMap() else store.query(ids)
        } catch (error: Exception) {
            // A failed provider query is not an empty cursor. Keep the IDs for a future restart.
            queryFailures++
            return DownloadResult(emptyList(), queryFailures < 3, error = error)
        }
        queryFailures = 0
        val events = mutableListOf<DownloadEvent>()
        var failure: Exception? = null
        val before = ids.toSet()
        for (id in before) {
            val row = rows[id]
            if (row == null) {
                ids.remove(id)
                events += DownloadEvent(id, null, DownloadState(DownloadPhase.CANCEL))
                continue
            }
            var state = row.state(id == cancel)
            var uri: Uri? = null
            try {
                when (state.phase) {
                    DownloadPhase.CANCEL -> store.remove(id)
                    DownloadPhase.SUCCESS -> uri = store.fileUri(id)
                    else -> Unit
                }
            } catch (error: Exception) {
                failure = error
                // If removal failed, keep the active job visible and cancellable.
                if (state.phase == DownloadPhase.CANCEL) state = row.state(false)
            }
            if (!state.phase.active) ids.remove(id)
            events += DownloadEvent(id, row.file, state, uri)
        }
        val duplicate = request != null && ids.any {
            val other = rows.getValue(it).file
            other.url == request.url || other.name.equals(request.name, ignoreCase = true)
        }
        if (request != null && !duplicate) {
            try {
                val id = store.enqueue(request)
                check(id > 0 && ids.add(id))
                events += DownloadEvent(id, request, DownloadState(DownloadPhase.PENDING))
            } catch (error: Exception) {
                failure = error
            }
        }
        if (ids != before) store.saveIds(ids)
        return DownloadResult(events, ids.isNotEmpty(), duplicate, failure)
    }
}
