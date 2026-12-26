package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.util.AtomicFile
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileNotFoundException

// The path and marker names are part of the v1.3.1 on-disk format.
internal object RuleFiles {
    private val books = File(appCtx.externalFiles, "ruleData/book")
    private val feeds = File(appCtx.externalFiles, "ruleData/rss")

    private fun path(base: File, owner: String, child: String? = null): File {
        val root = File(base, MD5Utils.md5Encode(owner))
        return if (child == null) root else File(root, MD5Utils.md5Encode(child))
    }

    private fun variable(folder: File, key: String) = File(folder, "${MD5Utils.md5Encode(key)}.txt")

    @Synchronized
    private fun read(file: File): String? = try {
        AtomicFile(file).openRead().bufferedReader().use { it.readText() }
    } catch (error: FileNotFoundException) {
        if (file.exists()) throw error
        null
    }

    private fun write(file: File, text: String) {
        val target = AtomicFile(file)
        val stream = target.startWrite()
        try {
            stream.write(text.toByteArray())
            target.finishWrite(stream)
        } catch (error: Throwable) {
            target.failWrite(stream)
            throw error
        }
    }

    @Synchronized
    private fun put(root: File, owner: String, child: String?, key: String, value: String?) {
        val dir = path(root, owner, child)
        val file = variable(dir, key)
        if (value == null) return AtomicFile(file).delete()
        check(dir.isDirectory || dir.mkdirs()) { "无法创建规则目录" }
        val marker = File(path(root, owner), if (root == books) "bookUrl.txt" else "origin.txt")
        if (!marker.isFile) write(marker, owner)
        if (root == feeds && child != null) {
            val article = File(dir, "origin.txt")
            if (!article.isFile) write(article, child)
        }
        write(file, value)
    }

    fun putBookVariable(bookUrl: String, key: String, value: String?) = put(books, bookUrl, null, key, value)

    fun getBookVariable(bookUrl: String, key: String) = read(variable(path(books, bookUrl), key))

    fun hasBookVariable(bookUrl: String, key: String): Boolean {
        val file = variable(path(books, bookUrl), key)
        return file.isFile || File("$file.bak").isFile
    }

    fun putChapterVariable(bookUrl: String, chapterUrl: String, key: String, value: String?) =
        put(books, bookUrl, chapterUrl, key, value)

    fun getChapterVariable(bookUrl: String, chapterUrl: String, key: String) =
        read(variable(path(books, bookUrl, chapterUrl), key))

    fun putRssVariable(origin: String, link: String, key: String, value: String?) =
        put(feeds, origin, link, key, value)

    fun getRssVariable(origin: String, link: String, key: String) = read(variable(path(feeds, origin, link), key))

    suspend fun clearInvalid() = withContext(IO) {
        for (root in listOf(books, feeds)) {
            for (dir in root.listFiles().orEmpty()) {
                ensureActive()
                if (dir.canonicalFile != File(root.canonicalFile, dir.name)) continue
                val marker = File(dir, if (root == books) "bookUrl.txt" else "origin.txt")
                // Acquire SQLite before the file lock, like a chapter variable commit.
                appDb.runInTransaction {
                    synchronized(RuleFiles) {
                        val id = if (dir.isDirectory) read(marker) else null
                        val keep = id != null && if (root == books) appDb.bookDao.has(id) else appDb.rssSourceDao.has(id)
                        if (!keep) dir.deleteRecursively()
                    }
                }
            }
        }
    }
}
