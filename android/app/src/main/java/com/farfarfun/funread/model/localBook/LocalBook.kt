package com.farfarfun.funread.model.localBook

import android.net.Uri
import android.os.ParcelFileDescriptor
import android.util.Base64
import androidx.documentfile.provider.DocumentFile
import com.script.ScriptBindings
import com.script.rhino.RhinoScriptEngine
import com.farfarfun.funread.R
import com.farfarfun.funread.api.StoredBookRemote
import com.farfarfun.funread.api.restoreArchivedFile
import com.farfarfun.funread.api.importBookArchive
import com.farfarfun.funread.api.importSingleBook
import com.farfarfun.funread.api.isShelfFile
import com.farfarfun.funread.api.mergeLocalDetails
import com.farfarfun.funread.api.removeLocalBookFiles
import com.farfarfun.funread.api.storeBookStream
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.exception.EmptyFileException
import com.farfarfun.funread.exception.NoBooksDirException
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.exception.TocEmptyException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.cacheLocalUri
import com.farfarfun.funread.help.book.discardLocalUri
import com.farfarfun.funread.help.book.getArchiveUri
import com.farfarfun.funread.help.book.getLocalUri
import com.farfarfun.funread.help.book.getRemoteUrl
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.isMobi
import com.farfarfun.funread.help.book.isPdf
import com.farfarfun.funread.help.book.isUmd
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.webBook.uniqueByUrl
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.isDataUrl
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.toReadPfd
import kotlinx.coroutines.runBlocking
import org.apache.commons.text.StringEscapeUtils
import splitties.init.appCtx
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream
import java.util.regex.Pattern
import kotlin.coroutines.coroutineContext

/**
 * 书籍文件导入 目录正文解析
 * 支持在线文件(txt epub umd 压缩文件 本地文件
 */
object LocalBook {

    private val nameAuthorPatterns = arrayOf(
        Pattern.compile("(.*?)《([^《》]+)》.*?作者：(.*)"),
        Pattern.compile("(.*?)《([^《》]+)》(.*)"),
        Pattern.compile("(^)(.+) 作者：(.+)$"),
        Pattern.compile("(^)(.+) by (.+)$")
    )

    @Throws(FileNotFoundException::class, SecurityException::class)
    fun getBookInputStream(book: Book): InputStream = openBook(book) { it.inputStream(appCtx) }

    internal fun getBookDescriptor(book: Book): ParcelFileDescriptor = openBook(book) { it.toReadPfd(appCtx) }

    private inline fun <T : Any> openBook(book: Book, open: (Uri) -> Result<T>): T {
        val uri = book.getLocalUri()
        val first = open(uri)
        first.getOrNull()?.let { return it }
        if (book.discardLocalUri(uri)) {
            // A cached URI may predate a move. Prefer the remaining copy over restoring from an older archive.
            val current = book.getLocalUri()
            if (current != uri) open(current).getOrNull()?.let { return it }
        }
        // Recovery only resolves the file. Reimporting here would delete the user's directory and edits.
        val archive = book.getArchiveUri()
        val restored = when {
            archive != null -> restoreArchivedFile(book, archive)
            book.getRemoteUrl() != null -> downloadRemoteBook(book)
            else -> null
        }
        if (restored != null) return open(restored).getOrThrow().also { book.cacheLocalUri(restored) }
        val cause = first.exceptionOrNull()
        if (cause is SecurityException) throw cause
        throw FileNotFoundException("${uri.path} 文件不存在").also { it.initCause(cause) }
    }

    internal fun restoreBookFile(book: Book, input: InputStream): Uri =
        storeBookStream(input, if (book.isArchive) book.archiveName else book.originName, owner = book).first

    fun getLastModified(book: Book): Result<Long> {
        return kotlin.runCatching {
            val uri = if (book.bookUrl.startsWith('/')) Uri.fromFile(File(book.bookUrl)) else Uri.parse(book.bookUrl)
            if (uri.isContentScheme()) {
                return@runCatching DocumentFile.fromSingleUri(appCtx, uri)!!.lastModified()
            }
            val file = File(uri.path!!)
            if (file.exists()) {
                return@runCatching file.lastModified()
            }
            throw FileNotFoundException("${uri.path} 文件不存在")
        }
    }

    @Throws(TocEmptyException::class)
    fun getChapterList(book: Book): ArrayList<BookChapter> = getChapterList(book, detectChanges = true)

    internal fun getChapterList(book: Book, detectChanges: Boolean): ArrayList<BookChapter> {
        val chapters = parser(book)?.getChapterList(book) ?: TextFile.getChapterList(book, detectChanges)
        if (chapters.isEmpty()) {
            throw TocEmptyException(appCtx.getString(R.string.chapter_list_empty))
        }
        val list = chapters.uniqueByUrl(fromEnd = false, reverse = false) { it.url }
        list.forEachIndexed { index, bookChapter ->
            bookChapter.index = index
            if (bookChapter.title.isEmpty()) {
                bookChapter.title = "无标题章节"
            }
        }
        val replaceRules = ContentProcessor.get(book).getTitleReplaceRules()
        book.durChapterTitle = list.getOrElse(book.durChapterIndex) { list.last() }
            .getDisplayTitle(replaceRules, book.getUseReplaceRule())
        book.latestChapterTitle =
            list.getOrElse(book.simulatedTotalChapterNum() - 1) { list.last() }
                .getDisplayTitle(replaceRules, book.getUseReplaceRule())
        book.totalChapterNum = list.size
        book.latestChapterTime = System.currentTimeMillis()
        return list
    }

    fun getContent(book: Book, chapter: BookChapter): String? = getContent(book, chapter, strict = false)

    fun getContent(book: Book, chapter: BookChapter, strict: Boolean): String? {
        var content = try {
            val reader = parser(book)
            if (reader == null) TextFile.getContent(book, chapter) else reader.getContent(book, chapter)
        } catch (e: Exception) {
            if (strict) throw e
            e.printOnDebug()
            AppLog.put("获取本地书籍内容失败\n${e.localizedMessage}", e)
            "获取本地书籍内容失败\n${e.localizedMessage}"
        }
        if (book.isEpub) {
            content ?: return null
            if (content.indexOf('&') > -1) {
                content = content.replace("&lt;img", "&lt; img", true)
                return StringEscapeUtils.unescapeHtml4(content)
            }
        }

        if (content.isNullOrEmpty()) {
            return null
        }

        return content
    }

    fun getCoverPath(book: Book): String {
        return getCoverPath(book.bookUrl)
    }

    private fun getCoverPath(bookUrl: String): String {
        return FileUtils.getPath(
            appCtx.externalFiles,
            "covers",
            "${MD5Utils.md5Encode16(bookUrl)}.jpg"
        )
    }

    /**
     * 导入本地文件
     */
    fun importFile(uri: Uri): Book = importSingleBook(FileDoc.fromUri(uri, false))

    internal fun newFileBook(file: FileDoc): Book {
        if (file.size == 0L) throw EmptyFileException("Unexpected empty File")
        val (name, author) = analyzeNameAuthor(file.name)
        return Book(
            type = BookType.text or BookType.local,
            bookUrl = file.toString(),
            name = name,
            author = author,
            originName = file.name,
            latestChapterTime = file.lastModified
        ).also(::upBookInfo)
    }

    private fun parser(book: Book): BaseLocalBookParse? = when {
        book.isEpub -> EpubFile
        book.isUmd -> UmdFile
        book.isPdf -> PdfFile
        book.isMobi -> MobiFile
        else -> null
    }

    fun upBookInfo(book: Book) {
        parser(book)?.upBookInfo(book)
    }

    internal fun clearParsers() {
        TextFile.clear()
        EpubFile.clear()
        MobiFile.clear()
        PdfFile.clear()
        UmdFile.clear()
    }

    /* 导入压缩包内的书籍 */
    fun importArchiveFile(
        archiveFileUri: Uri,
        saveFileName: String? = null,
        filter: ((String) -> Boolean)? = null
    ): List<Book> = importBookArchive(FileDoc.fromUri(archiveFileUri, false), saveAs = saveFileName, filter = filter)

    fun importFiles(uri: Uri): List<Book> {
        val file = FileDoc.fromUri(uri, false)
        return if (ArchiveUtils.isArchive(file.name)) {
            importArchiveFile(uri) { fileKind(it) == FileKind.BOOK }
        } else {
            listOf(importFile(uri))
        }
    }

    /**
     * 从文件分析书籍必要信息（书名 作者等）
     */
    private fun analyzeNameAuthor(fileName: String): Pair<String, String> {
        val tempFileName = fileName.substringBeforeLast(".")
        var name = ""
        var author = ""
        if (!AppConfig.bookImportFileName.isNullOrBlank()) {
            try {
                //在用户脚本后添加捕获author、name的代码，只要脚本中author、name有值就会被捕获
                val js =
                    AppConfig.bookImportFileName + "\nJSON.stringify({author:author,name:name})"
                //在脚本中定义如何分解文件名成书名、作者名
                val jsonStr = RhinoScriptEngine.run {
                    val bindings = ScriptBindings()
                    bindings["src"] = tempFileName
                    eval(js, bindings)
                }.toString()
                val bookMess = GSON.fromJsonObject<HashMap<String, String>>(jsonStr)
                    .getOrThrow()
                name = bookMess["name"] ?: ""
                author = bookMess["author"]?.takeIf { it.length != tempFileName.length } ?: ""
            } catch (e: Exception) {
                AppLog.put("执行导入文件名规则出错\n${e.localizedMessage}", e)
            }
        }
        if (name.isBlank()) {
            val fields = fileCredits(tempFileName)
            if (fields == null) {
                for (pattern in nameAuthorPatterns) {
                    pattern.matcher(tempFileName).takeIf { it.find() }?.run {
                        val credit = group(1).orEmpty() + group(3).orEmpty()
                        return group(2)!! to BookHelp.formatBookAuthor(credit)
                    }
                }
            } else if (fields.isNotEmpty()) {
                val credit = tempFileName.take(fields[0]) + tempFileName.substring(fields[3])
                return tempFileName.substring(fields[1], fields[2]) to BookHelp.formatBookAuthor(credit)
            }
            name = BookHelp.formatBookName(tempFileName)
            author = BookHelp.formatBookAuthor(tempFileName.replace(name, ""))
                .takeIf { it.length != tempFileName.length } ?: ""
        }
        return Pair(name, author)
    }

    fun deleteBook(book: Book, deleteOriginal: Boolean) {
        runCatching { removeLocalBookFiles(book, deleteOriginal) }
            .onFailure { AppLog.put("清理本地书籍失败", it) }
    }

    /**
     * 下载在线的文件
     */
    suspend fun saveBookFile(
        str: String,
        fileName: String,
        source: BaseSource? = null,
    ): Uri {
        val storage = AppConfig.defaultBookTreeUri ?: throw NoBooksDirException()
        return storeBookStream(openDownload(str, source), fileName, storage, context = coroutineContext).first
    }

    internal suspend fun openDownload(str: String, source: BaseSource?): InputStream {
        return when {
            str.isAbsUrl() -> AnalyzeUrl(
                str, source = source, callTimeout = 0,
                coroutineContext = coroutineContext
            ).getInputStreamAwait()

            str.isDataUrl() -> ByteArrayInputStream(
                Base64.decode(
                    str.substringAfter("base64,"),
                    Base64.DEFAULT
                )
            )

            else -> throw NoStackTraceException("在线导入书籍支持http/https/DataURL")
        }
    }

    @Throws(SecurityException::class)
    fun saveBookFile(
        inputStream: InputStream,
        fileName: String
    ): Uri = storeBookStream(inputStream, fileName).first

    internal inline fun <T> stageBookFile(input: InputStream, dir: File, publish: (File) -> T): T {
        val staged = File.createTempFile("book-recovery", ".tmp", dir)
        try {
            staged.outputStream().use { check(input.copyTo(it) > 0) { "下载书籍为空" } }
            return publish(staged)
        } finally {
            staged.delete()
        }
    }

    fun isOnBookShelf(fileName: String): Boolean = isShelfFile(fileName)

    //文件类书源 合并在线书籍信息 在线 > 本地
    fun mergeBook(localBook: Book, onLineBook: Book?): Book = mergeLocalDetails(localBook, onLineBook)

    private fun downloadRemoteBook(localBook: Book): Uri? {
        val webDavUrl = localBook.getRemoteUrl()
        if (webDavUrl.isNullOrBlank()) throw NoStackTraceException("Book file is not webDav File")
        try {
            return runBlocking { StoredBookRemote(webDavUrl).restore(localBook) }
        } catch (e: Exception) {
            e.printOnDebug()
            AppLog.put("自动下载webDav书籍失败", e)
            return null
        }
    }

}
