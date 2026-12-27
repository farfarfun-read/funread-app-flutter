package com.farfarfun.funread

import android.graphics.Bitmap
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.DetailWrite
import com.farfarfun.funread.api.storeEditorCover
import com.farfarfun.funread.api.ShelfGroupSelection
import com.farfarfun.funread.api.persistDetails
import com.farfarfun.funread.api.setShelfGroups
import com.farfarfun.funread.api.inShelfMask
import com.farfarfun.funread.api.isUserGroupId
import com.farfarfun.funread.api.removeShelfGroup
import com.farfarfun.funread.api.reorderShelfGroups
import com.farfarfun.funread.api.retainedShelfMask
import com.farfarfun.funread.api.saveGroupEdit
import com.farfarfun.funread.api.showShelfGroup
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.help.book.selectGroup
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.MD5Utils
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runBlocking
import java.io.File
import java.io.IOException
import java.io.InputStream

internal fun checkShelfGroups() {
    val start = java.time.LocalDate.now().minusDays(2)
    val config = Book.ReadConfig(readSimulating = true, startDate = start, dailyChapters = 2)
    val date = org.json.JSONObject(Book.Converters().readConfigToString(config)).getJSONObject("startDate")
    check(date.getInt("year") == start.year && date.getInt("month") == start.monthValue &&
        date.getInt("day") == start.dayOfMonth) { date.toString() }
    checkEditorCover()
    val groups = appDb.bookGroupDao
    val books = appDb.bookDao
    val book = Book(bookUrl = "https://groups.invalid/test", name = "CI-groups", group = Long.MIN_VALUE or 1L)
    val builtIns = listOf(BookGroup.IdRoot, BookGroup.IdAll, BookGroup.IdLocal, BookGroup.IdAudio,
        BookGroup.IdNetNone, BookGroup.IdLocalNone, BookGroup.IdError)
    check(builtIns.none { it.isUserGroupId() || BookGroup(it).inShelfMask(-1L) })
    check(runCatching { removeShelfGroup(BookGroup(BookGroup.IdAll)) }.isFailure)
    check(runCatching { saveGroupEdit(null, "  ", -1, true, null) }.isFailure)

    // Always roll back the fixture, including any previously occupied bits.
    val rollback = Exception("rollback")
    val result = runCatching {
        appDb.runInTransaction(Runnable {
            groups.getByID(Long.MIN_VALUE)?.let { groups.delete(it) }
            val low = (0..62).map { BookGroup(1L shl it, "CI-$it", order = it) }
            groups.insert(*low.toTypedArray())
            books.insert(book)
            check(groups.canAddGroup && groups.idsSum == Long.MAX_VALUE)
            val last = saveGroupEdit(null, "last", -1, true, null)
            check(last.groupId == Long.MIN_VALUE && !groups.canAddGroup && groups.idsSum == -1L)
            check(books.currentGroups(book.bookUrl) == 1L)
            check(runCatching { saveGroupEdit(null, "overflow", -1, true, null) }.isFailure)
            check(groups.getByID(last.groupId) == last)

            val mask = selectGroup(1L, last.groupId, true)
            check(mask == book.group && selectGroup(mask, last.groupId, true) == mask)
            check(selectGroup(mask, last.groupId, false) == 1L)
            books.setGroups(book.bookUrl, mask)
            check(books.getBooksByGroup(last.groupId).any { it.bookUrl == book.bookUrl })
            check(groups.getGroupNames(mask).toSet() == setOf("CI-0", "last"))
            val names = groups.all.associate { it.groupId to it.groupName }
            val selection = ShelfGroupSelection(mask, names)
            check(selection.confirm() == mask)
            setShelfGroups(listOf(book), selection, append = false)
            check(books.currentGroups(book.bookUrl) == mask)

            showShelfGroup(last, false)
            reorderShelfGroups(mapOf(last to 72))
            val edited = saveGroupEdit(last, "edited", 1, false, "cover")
            check(edited == last.copy(groupName = "edited", order = 72, show = false,
                bookSort = 1, enableRefresh = false, cover = "cover"))
            check(runCatching { saveGroupEdit(last, "stale", -1, true, null) }.isFailure)
            check(runCatching { removeShelfGroup(last) }.isFailure)
            check(runCatching { reorderShelfGroups(mapOf(low.first() to 3, last to 4)) }.isFailure)
            check(groups.getByID(1L) == low.first() && groups.getByID(last.groupId) == edited)
            removeShelfGroup(edited)
            check(books.currentGroups(book.bookUrl) == 1L)
            check(runCatching { saveGroupEdit(edited, "deleted", -1, true, null) }.isFailure)
            val other = saveGroupEdit(null, "replacement", -1, true, null)
            check(other.groupId == last.groupId)
            check(retainedShelfMask(mask, names, groups.all) == 1L)
            check(runCatching { selection.confirm() }.isFailure)
            check(runCatching { setShelfGroups(listOf(book), selection, append = true) }.isFailure)
            check(runCatching { persistDetails(book, null, DetailWrite.Add, selection) }.isFailure)
            check(books.currentGroups(book.bookUrl) == 1L)
            check(persistDetails(book, null, DetailWrite.Save).group == 1L)
            check(runCatching { showShelfGroup(edited, false) }.isFailure)
            check(groups.getByID(other.groupId) == other)
            removeShelfGroup(other)
            groups.update(low.first().copy(order = Int.MAX_VALUE))
            check(runCatching { saveGroupEdit(null, "overflow", -1, true, null) }.isFailure)
            throw rollback
        })
    }
    val failure = result.exceptionOrNull() ?: error("Rollback expected")
    if (failure !== rollback) throw failure
}

private fun checkEditorCover() = runBlocking(IO) {
    val cache = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val root = File(cache, "cover-${System.nanoTime()}")
    check(root.mkdir())
    try {
        val source = root.resolve("original.png")
        val directory = root.resolve("covers")
        val image = Bitmap.createBitmap(2, 3, Bitmap.Config.ARGB_8888)
        try {
            source.outputStream().use { check(image.compress(Bitmap.CompressFormat.PNG, 100, it)) }
        } finally {
            image.recycle()
        }
        val doc = FileDoc.fromFile(source)
        val bytes = source.readBytes()
        var opened = 0
        val saved = storeEditorCover(doc, directory) {
            check(++opened == 1)
            bytes.inputStream()
        }
        check(saved.name == bytes.inputStream().use { MD5Utils.md5Encode(it) } + ".png")
        check(storeEditorCover(doc, directory) == saved)
        check(runCatching { storeEditorCover(doc, directory) { throw SecurityException("revoked") } }.isFailure)
        check(runCatching { storeEditorCover(doc, directory) { bytes.dropLast(1).toByteArray().inputStream() } }.isFailure)
        check(runCatching { storeEditorCover(doc.copy(size = 0), directory) { "invalid".byteInputStream() } }.isFailure)
        val partial = object : InputStream() {
            var read = 0
            override fun read(): Int = if (read++ == 0) 1 else throw IOException("incomplete")
        }
        check(runCatching { storeEditorCover(doc, directory) { partial } }.isFailure)
        check(directory.listFiles()?.single() == saved && saved.readBytes().contentEquals(bytes))
        check(source.readBytes().contentEquals(bytes))
        val svg = root.resolve("图.svg")
        svg.writeText("""<svg xmlns="http://www.w3.org/2000/svg" width="4" height="6"><rect width="4" height="6"/></svg>""")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".fileProvider", svg)
        val vector = storeEditorCover(FileDoc.fromUri(uri, false), directory)
        check(vector.extension == "svg" && vector.readBytes().contentEquals(svg.readBytes()))
        svg.writeText("<invalid/>")
        check(runCatching { storeEditorCover(FileDoc.fromUri(uri, false), directory) }.isFailure)
        check(directory.listFiles()?.toSet() == setOf(saved, vector))
    } finally {
        root.deleteRecursively()
    }
}
