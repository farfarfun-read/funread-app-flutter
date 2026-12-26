package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.model.localBook.LocalBook

internal fun setShelfUpdates(urls: List<String>, enabled: Boolean) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        for (url in urls) {
            val current = dao.currentType(url) ?: continue
            dao.setUpdates(url, enabled, updateType(current, enabled))
        }
    }
}

internal fun setShelfGroups(urls: List<String>, chosen: Long, append: Boolean) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        for (url in urls) {
            val current = dao.currentGroups(url) ?: continue
            dao.setGroups(url, assignGroups(current, chosen, append))
        }
    }
}

internal fun setShelfGroups(targets: List<Book>, selection: ShelfGroupSelection, append: Boolean) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        val mask = selection.confirm()
        for (target in targets) {
            val current = dao.getBook(target.bookUrl)
            check(current != null && current.sameSourceBook(target)) { "所选书籍已变更，请重新选择" }
            dao.setGroups(current.bookUrl, assignGroups(current.group, mask, append))
        }
    }
}

internal fun setShelfOrder(changes: Map<String, Int>) {
    appDb.runInTransaction {
        changes.forEach { (url, order) -> appDb.bookDao.setOrder(url, order) }
    }
}

private inline fun Book.updateActive(change: (Book) -> Unit) {
    change(this)
    for (active in listOf(ReadBook.book, AudioPlay.book, ReadManga.book)) {
        if (active != null && active !== this && active.bookUrl == bookUrl) change(active)
    }
}

internal fun Book.setShelfUpdateEnabled(enabled: Boolean) {
    setShelfUpdates(listOf(bookUrl), enabled)
    updateActive {
        it.canUpdate = enabled
        it.type = updateType(it.type, enabled)
    }
}

internal fun Book.saveShelfCover(cover: String) {
    appDb.bookDao.setCover(bookUrl, cover)
    updateActive { it.customCoverUrl = cover }
}

internal fun Book.saveShelfGroup(mask: Long) {
    setShelfGroups(listOf(bookUrl), mask, append = false)
    updateActive { it.group = mask }
}

internal fun Book.saveShelfGroup(selection: ShelfGroupSelection) {
    setShelfGroups(listOf(this), selection, append = false)
    updateActive { if (it.sameSourceBook(this)) it.group = selection.mask }
}

internal fun Book.saveShelfVariable(value: String?) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        val current = checkNotNull(dao.getBook(bookUrl)) { "书籍已删除" }
        check(current.sameSourceBook(this)) { "书籍已变更" }
        current.putCustomVariable(value)
        dao.setBookVariables(bookUrl, current.variable)
        check(dao.getBook(bookUrl)?.getCustomVariable() == value.orEmpty()) { "书籍变量保存失败" }
        current.markVariableChanges(listOf("custom"))
        publishVariables(current)
    }
}

internal fun Book.publishVariables(current: Book) {
    updateActive {
        if (!it.sameSourceBook(current)) return@updateActive
        it.variableMap.clear()
        it.variableMap.putAll(current.variableMap)
        it.variable = current.variable
    }
}

internal fun Book.saveTocPosition(chapter: Int, position: Int) {
    appDb.bookDao.setTocPosition(bookUrl, chapter, position)
    durChapterIndex = chapter
    durChapterPos = position
}

internal fun Book.moveToShelfTop() {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        order = dao.minOrder - 1
        durChapterTime = System.currentTimeMillis()
        dao.setTop(bookUrl, order, durChapterTime)
    }
}

internal fun removeShelfBooks(targets: List<Book>, deleteOriginal: Boolean) {
    val dao = appDb.bookDao
    val removed = appDb.runInTransaction(java.util.concurrent.Callable {
        val current = targets.mapNotNull { target ->
            dao.getBook(target.bookUrl)?.takeIf { it.sameSourceBook(target) }
        }
        if (current.isNotEmpty()) dao.delete(*current.toTypedArray())
        current
    })
    for (book in removed) {
        if (ReadBook.book?.bookUrl == book.bookUrl) ReadBook.book = null
        if (book.isLocal) LocalBook.deleteBook(book, deleteOriginal)
    }
}

// Public Book.save()/delete() remain available to downloaded source scripts.
internal fun saveBookRow(book: Book) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        if (dao.has(book.bookUrl)) dao.update(book) else {
            check(!dao.has(book.name, book.author)) { "书架已存在同名书籍《${book.name}》" }
            dao.insert(book)
        }
    }
}

internal fun deleteBookRow(book: Book) {
    appDb.bookDao.delete(book)
    if (ReadBook.book?.bookUrl == book.bookUrl) ReadBook.book = null
}
