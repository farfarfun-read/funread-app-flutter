@file:Suppress("unused")

package com.farfarfun.funread.help.book

import android.net.Uri
import androidx.core.net.toUri
import com.script.buildScriptBindings
import com.script.rhino.RhinoScriptEngine
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.data.entities.BaseBook
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.api.RuleFiles
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.isUri
import com.farfarfun.funread.utils.normalizeFileName
import splitties.init.appCtx
import java.io.File
import java.time.LocalDate
import com.farfarfun.funread.api.visibleChapters
import com.farfarfun.funread.api.downloadedArchive
import com.farfarfun.funread.api.movedLocalFile
import java.util.concurrent.ConcurrentHashMap


val Book.isAudio: Boolean
    get() = isType(BookType.audio)

val Book.isImage: Boolean
    get() = isType(BookType.image)

val Book.isLocal: Boolean
    get() {
        if (type == 0) {
            return origin == BookType.localTag || origin.startsWith(BookType.webDavTag)
        }
        return isType(BookType.local)
    }

val Book.isLocalTxt: Boolean
    get() = isLocal && originName.endsWith(".txt", true)

val Book.isEpub: Boolean
    get() = isLocal && originName.endsWith(".epub", true)

val Book.isUmd: Boolean
    get() = isLocal && originName.endsWith(".umd", true)

val Book.isPdf: Boolean
    get() = isLocal && originName.endsWith(".pdf", true)

val Book.isMobi: Boolean
    get() = isLocal && (originName.endsWith(".mobi", true) ||
            originName.endsWith(".azw3", true) ||
            originName.endsWith(".azw", true))

val Book.isOnLineTxt: Boolean
    get() = !isLocal && isType(BookType.text)

val Book.isWebFile: Boolean
    get() = isType(BookType.webFile)

val Book.isUpError: Boolean
    get() = isType(BookType.updateError)

val Book.isArchive: Boolean
    get() = isType(BookType.archive)

val Book.isNotShelf: Boolean
    get() = isType(BookType.notShelf)

val Book.archiveName: String
    get() {
        if (!isArchive) throw NoStackTraceException("Book is not deCompressed from archive")
        // local_book::archive.rar
        // webDav::https://...../archive.rar
        return if (origin.startsWith(BookType.webDavTag)) {
            Uri.parse(CustomUrl(origin.removePrefix(BookType.webDavTag)).getUrl()).lastPathSegment.orEmpty()
        } else origin.substringAfter("::").substringAfterLast("/")
    }

private val localUriCache by lazy {
    ConcurrentHashMap<String, Uri>()
}

internal fun Book.usesLocalUri(uri: Uri): Boolean =
    uri.toString() == bookUrl || (uri.scheme == "file" && uri.path == bookUrl)


fun Book.getLocalUri(): Uri {
    if (!isLocal) {
        throw NoStackTraceException("不是本地书籍")
    }
    localUriCache[bookUrl]?.let { return it }
    val uri = if (bookUrl.isUri()) bookUrl.toUri() else Uri.fromFile(File(bookUrl))
    val resolved = uri.inputStream(appCtx).getOrNull()?.use { uri } ?: movedLocalFile(this) ?: return uri
    // Only the directory transaction moves the stored URL and chapter cache.
    cacheLocalUri(resolved)
    return resolved
}

fun Book.getArchiveUri(): Uri? {
    if (!isArchive || AppConfig.defaultBookTreeUri.isNullOrBlank()) return null
    return downloadedArchive(archiveName)?.uri
}

fun Book.cacheLocalUri(uri: Uri) {
    localUriCache[bookUrl] = uri
}

fun Book.removeLocalUriCache() {
    localUriCache.remove(bookUrl)
}

internal fun Book.discardLocalUri(uri: Uri) = localUriCache.remove(bookUrl, uri)

fun Book.getRemoteUrl(): String? {
    if (origin.startsWith(BookType.webDavTag)) {
        return origin.substring(BookType.webDavTag.length)
    }
    return null
}

fun Book.setType(@BookType.Type vararg types: Int) {
    type = 0
    addType(*types)
}

fun Book.addType(@BookType.Type vararg types: Int) {
    types.forEach {
        type = type or it
    }
}

fun Book.removeType(@BookType.Type vararg types: Int) {
    types.forEach {
        type = type and it.inv()
    }
}

fun Book.removeAllBookType() {
    removeType(BookType.allBookType)
}

fun Book.clearType() {
    type = 0
}

fun Book.isType(@BookType.Type bookType: Int): Boolean = type and bookType > 0

fun Book.upType() {
    if (type < 8) {
        val local = origin == BookType.localTag || origin.startsWith(BookType.webDavTag)
        restoreBookType(local)
    }
}

fun Book.primaryStr(): String {
    return origin + bookUrl
}

fun Book.updateTo(newBook: Book): Book {
    newBook.durChapterIndex = durChapterIndex
    newBook.durChapterTitle = durChapterTitle
    newBook.durChapterPos = durChapterPos
    newBook.durChapterTime = durChapterTime
    newBook.group = group
    newBook.order = order
    newBook.customCoverUrl = customCoverUrl
    newBook.customIntro = customIntro
    newBook.customTag = customTag
    newBook.canUpdate = canUpdate
    newBook.readConfig = readConfig
    val variableMap = variableMap.toMutableMap()
    variableMap.keys.removeIf {
        newBook.hasVariable(it)
    }
    newBook.variableMap.putAll(variableMap)
    newBook.variable = GSON.toJson(newBook.variableMap)
    return newBook
}

fun Book.hasVariable(key: String): Boolean {
    return variableMap.contains(key) || RuleFiles.hasBookVariable(bookUrl, key)
}

fun Book.getFolderNameNoCache(): String {
    return cachePrefix(name) + MD5Utils.md5Encode16(bookUrl)
}

fun Book.getBookSource(): BookSource? {
    return editedBookSource(origin)
}

fun Book.isLocalModified(): Boolean {
    if (!isLocal) return false
    val resolved = localUriCache[bookUrl]
    return (resolved != null && !usesLocalUri(resolved)) ||
        LocalBook.getLastModified(this).getOrDefault(0L) > latestChapterTime
}

fun Book.releaseHtmlData() {
    infoHtml = null
    tocHtml = null
}

fun Book.isSameNameAuthor(other: Any?): Boolean {
    if (other is BaseBook) {
        return name == other.name && author == other.author
    }
    return false
}

fun Book.getExportFileName(suffix: String): String {
    val jsStr = AppConfig.bookExportFileName
    if (jsStr.isNullOrBlank()) {
        return "$name 作者：${getRealAuthor()}.$suffix"
    }
    val bindings = buildScriptBindings { bindings ->
        bindings["epubIndex"] = ""// 兼容老版本,修复可能存在的错误
        bindings["name"] = name
        bindings["author"] = getRealAuthor()
    }
    return kotlin.runCatching {
        RhinoScriptEngine.eval(jsStr, bindings).toString() + "." + suffix
    }.onFailure {
        AppLog.put("导出书名规则错误,使用默认规则\n${it.localizedMessage}", it)
    }.getOrDefault("$name 作者：${getRealAuthor()}.$suffix")
}

/**
 * 获取分割文件后的文件名
 */
fun Book.getExportFileName(
    suffix: String,
    epubIndex: Int,
    jsStr: String? = AppConfig.episodeExportFileName
): String {
    // 默认规则
    val default = "$name 作者：${getRealAuthor()} [${epubIndex}].$suffix"
    if (jsStr.isNullOrBlank()) {
        return default
    }
    val bindings = buildScriptBindings { bindings ->
        bindings["name"] = name
        bindings["author"] = getRealAuthor()
        bindings["epubIndex"] = epubIndex
    }
    return kotlin.runCatching {
        RhinoScriptEngine.eval(jsStr, bindings).toString() + "." + suffix
    }.onFailure {
        AppLog.put("导出书名规则错误,使用默认规则\n${it.localizedMessage}", it)
    }.getOrDefault(default).normalizeFileName()
}

fun Book.simulatedTotalChapterNum(actual: Int = totalChapterNum): Int {
    if (!config.readSimulating) return actual
    val today = LocalDate.now()
    return visibleChapters(totalChapterNum, config.startChapter ?: 0, config.dailyChapters, config.startDate ?: today, today)
}

fun tryParesExportFileName(jsStr: String): Boolean {
    val bindings = buildScriptBindings { bindings ->
        bindings["name"] = "name"
        bindings["author"] = "author"
        bindings["epubIndex"] = "epubIndex"
    }
    return runCatching {
        RhinoScriptEngine.eval(jsStr, bindings)
        true
    }.getOrDefault(false)
}
