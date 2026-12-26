package com.farfarfun.funread

import android.app.DownloadManager
import android.app.Notification
import android.content.Intent
import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.DownloadFile
import com.farfarfun.funread.api.DownloadPhase
import com.farfarfun.funread.api.DownloadQueue
import com.farfarfun.funread.api.DownloadRow
import com.farfarfun.funread.api.DownloadState
import com.farfarfun.funread.api.DownloadStore
import com.farfarfun.funread.api.downloadFile
import com.farfarfun.funread.api.state
import com.farfarfun.funread.model.Download
import com.farfarfun.funread.service.DownloadNotification
import com.farfarfun.funread.service.DownloadService

private class OfflineDownloadStore : DownloadStore {
    val rows = mutableMapOf<Long, DownloadRow>()
    var saved = emptySet<Long>()
    var nextId = 1L
    var queryCount = 0
    var offline = false
    var denyRemoval = false
    var denyEnqueue = false
    val removed = mutableListOf<Long>()
    val opened = mutableListOf<Long>()

    override fun restoreIds() = saved
    override fun saveIds(ids: Set<Long>) {
        saved = ids.toSet()
    }

    override fun query(ids: Set<Long>): Map<Long, DownloadRow> {
        check(ids.isNotEmpty())
        queryCount++
        check(!offline)
        return rows.filterKeys { it in ids }
    }

    override fun enqueue(file: DownloadFile): Long {
        check(!denyEnqueue)
        val id = nextId
        nextId += 1L shl 32
        rows[id] = DownloadRow(file)
        return id
    }

    override fun remove(id: Long) {
        check(!denyRemoval)
        check(rows.remove(id) != null)
        removed += id
    }

    override fun fileUri(id: Long): Uri {
        opened += id
        return Uri.parse("content://downloads/all_downloads/" + id)
    }
}

internal fun checkSystemDownloads() {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val url = "https://ci.invalid/snow+text.txt"
    val name = "雪 😀 + 100%.txt"
    val file = checkNotNull(downloadFile(url + "#fragment", name))
    check(file.url == url && file.name == name)
    check(Download.guessFileName(context, url, null) == "snow+text.txt")
    for (bad in listOf(null, "", "file:///one.txt", "data:text/plain,1", "https://", "https:///a", url + "\n")) {
        check(downloadFile(bad, name) == null)
    }
    for (bad in listOf(
        null, "", " ", ".", "..", "../x", "\\a", "x/y", "x\u0000y", "x\r", "abc\u202e.txt",
        "%2e%2e", "%2Fone", "..%255Csecret", "%25252f", "a%E2%80%AE.txt", "a%00b", "a%0a", "雪".repeat(86), "\uD800"
    )) check(downloadFile(url, bad) == null)
    for (escaped in listOf("+100%.txt", "%E9%9B%AA+%20%E9%9B%AA.txt", "100%zz")) {
        check(downloadFile(url, escaped)?.name == escaped)
    }
    check(downloadFile(url, "雪".repeat(85)) != null)
    val running = DownloadRow(file, DownloadManager.STATUS_RUNNING, 5L shl 30, 8L shl 30)
    check(running.state(false) == DownloadState(DownloadPhase.RUNNING, 62))
    check(running.copy(received = Long.MAX_VALUE - 1, total = Long.MAX_VALUE).state(false).percent == 99)
    check(running.copy(received = -9).state(false).percent == 0)
    check(running.copy(total = 0).state(false).percent == -1)
    check(running.copy(status = DownloadManager.STATUS_PAUSED).state(false).phase == DownloadPhase.PAUSED)
    check(running.copy(status = -1).state(true).phase == DownloadPhase.FAILED)

    val store = OfflineDownloadStore()
    var queue = DownloadQueue(store)
    val first = queue.update(file).events.single()
    check(first.state == DownloadState(DownloadPhase.PENDING))
    store.rows[first.id] = running
    check(queue.update(file.copy(name = "alias.txt")).duplicate)
    check(queue.update(file.copy(url = url + "?other", name = name.uppercase())).duplicate)
    val other = DownloadFile(url + "?other", "second.apk")
    val second = queue.update(other).events.single { it.file == other }
    check(first.id != second.id && first.id.toInt() == second.id.toInt())
    val notices = DownloadNotification(context)
    check(notices.tag(first.id) != notices.tag(second.id))
    val cancel = notices.cancelIntent(second.id)
    check(cancel.component?.className == DownloadService::class.java.name)
    check(cancel.getLongExtra("downloadId", 0L) == second.id)
    check(!cancel.filterEquals(notices.cancelIntent(first.id)))
    val waiting = notices.build(second)
    val progress = notices.build(first.copy(state = running.state(false)))
    check(waiting.extras.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE))
    check(progress.extras.getInt(Notification.EXTRA_PROGRESS) == 62)
    check(waiting.actions.single().actionIntent != progress.actions.single().actionIntent)

    // A restarted service can cancel its own jobs, never arbitrary IDs or already completed files.
    queue = DownloadQueue(store)
    check(queue.update(cancel = 9L).active && store.removed.isEmpty())
    store.denyRemoval = true
    check(queue.update(cancel = second.id).error != null && second.id in store.saved)
    store.denyRemoval = false
    check(queue.update(cancel = second.id).events.single { it.id == second.id }.state.phase == DownloadPhase.CANCEL)
    store.rows[second.id] = DownloadRow(other, DownloadManager.STATUS_SUCCESSFUL)
    check(queue.update(cancel = second.id).events.single().id == first.id)
    check(store.removed == listOf(second.id) && store.opened.isEmpty())
    store.rows[first.id] = running.copy(status = DownloadManager.STATUS_SUCCESSFUL)
    val done = queue.update(cancel = first.id)
    val success = done.events.single()
    check(!done.active && store.saved.isEmpty() && store.opened == listOf(first.id))
    check(success.state.phase == DownloadPhase.SUCCESS && store.rows.containsKey(first.id))
    val open = checkNotNull(notices.openIntent(success))
    check(open.action == Intent.ACTION_VIEW && open.data == success.uri)
    check(open.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION != 0)
    val finished = notices.build(success)
    check(finished.contentIntent != null && finished.group == null && finished.deleteIntent == null)
    val count = store.queryCount
    check(queue.update(cancel = first.id).events.isEmpty() && store.queryCount == count)

    val retry = queue.update(file).events.single()
    store.rows[retry.id] = running.copy(status = DownloadManager.STATUS_FAILED)
    val failed = queue.update(cancel = retry.id)
    check(!failed.active && failed.events.single().state.phase == DownloadPhase.FAILED)
    check(store.removed == listOf(second.id) && store.opened == listOf(first.id))
    val missing = queue.update(file).events.single()
    store.rows.remove(missing.id)
    check(!queue.update().active && store.saved.isEmpty())
    store.denyEnqueue = true
    check(queue.update(other).let { it.error != null && !it.active })
    store.denyEnqueue = false
    val unavailable = queue.update(other).events.single()
    store.offline = true
    repeat(2) { check(queue.update().active) }
    check(!queue.update().active && store.saved == setOf(unavailable.id))
    store.offline = false
    check(!DownloadQueue(store).update(cancel = unavailable.id).active)
    check(store.saved.isEmpty() && store.removed.last() == unavailable.id)
}
