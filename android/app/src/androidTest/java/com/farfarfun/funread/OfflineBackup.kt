package com.farfarfun.funread

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.storage.BackupAES
import com.farfarfun.funread.help.storage.BackupConfig
import com.farfarfun.funread.help.storage.Restore
import com.farfarfun.funread.help.storage.readPreferences
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.defaultSharedPreferences
import kotlinx.coroutines.Job
import splitties.init.appCtx
import java.io.File
import kotlin.coroutines.EmptyCoroutineContext

internal fun checkBackupFailures() {
    val dir = File(appCtx.cacheDir, "backup-test-${System.nanoTime()}")
    check(dir.mkdir())
    val key = "ciBackup-${dir.name}"
    val prefs = appCtx.defaultSharedPreferences
    val book = Book(bookUrl = "https://backup.invalid/$key", origin = "https://backup.invalid", name = key, author = "Fixture")
    val records = appDb.bookDao
    try {
        val xml = File(dir, "config.xml")
        val aes = BackupAES("fixture")
        val policy = BackupConfig.snapshot()
        for (value in listOf("雪 &amp; 甲", "乙")) {
            xml.writeText("""<map><string name="$key">$value</string></map>""" + "\n")
            check(xml.readPreferences(policy, aes).commit())
            check(prefs.getString(key, null) == value.replace("&amp;", "&"))
        }
        xml.writeText("""<map><string name="$key">lost</string></map>""")
        File(dir, "bookshelf.json").writeText(GSON.toJson(listOf(book)))
        val marks = File(dir, "bookmark.json")
        marks.writeText("[{")
        fun rejected() {
            check(runCatching { Restore.applyBackup(dir, EmptyCoroutineContext) }.isFailure)
            check(!records.has(book.bookUrl) && prefs.getString(key, null) == "乙")
        }
        rejected()
        check(marks.delete())
        File(dir, "servers.json").writeText("v2:broken")
        rejected()
        check(File(dir, "servers.json").delete())
        xml.writeText("""<map><string name="web_dav_password">v2:broken</string></map>""")
        rejected()
        check(xml.delete())
        check(runCatching { Restore.applyBackup(dir, Job().apply { cancel() }) }.isFailure)
        check(!records.has(book.bookUrl))
        val other = book.copy(bookUrl = book.bookUrl + "/other")
        records.insert(other)
        try {
            rejected()
            check(records.has(other.bookUrl))
        } finally {
            records.delete(other)
        }
    } finally {
        records.delete(book)
        prefs.edit().remove(key).commit()
        dir.deleteRecursively()
    }
}
