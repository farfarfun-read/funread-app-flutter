package com.farfarfun.funread.model.localBook

import android.net.Uri
import android.util.Base64
import androidx.documentfile.provider.DocumentFile
import com.script.ScriptBindings
import com.script.rhino.RhinoScriptEngine
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.exception.EmptyFileException
import com.farfarfun.funread.exception.NoBooksDirException
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.exception.TocEmptyException
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.addType
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.cacheLocalUri
import com.farfarfun.funread.help.book.checkLocalTarget
import com.farfarfun.funread.help.book.getArchiveUri
import com.farfarfun.funread.help.book.getLocalUri
import com.farfarfun.funread.help.book.getRemoteUrl
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.isMobi
import com.farfarfun.funread.help.book.isPdf
import com.farfarfun.funread.help.book.isUmd
import com.farfarfun.funread.help.book.removeLocalUriCache
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.lib.webdav.WebDavException
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.webBook.uniqueByUrl
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getFile
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.isDataUrl
import com.farfarfun.funread.utils.printOnDebug
import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.apache.commons.text.StringEscapeUtils
import splitties.init.appCtx
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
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
    fun getBookInputStream(book: Book): InputStream {
        val uri = book.getLocalUri()
        uri.inputStream(appCtx).getOrNull()?.let { return it }
        book.removeLocalUriCache()
        // Recovery only resolves the file. Reimporting here would delete the user's directory and edits.
        val archive = book.getArchiveUri()
        val restored = when {
            archive != null -> restoreArchiveEntry(book, archive)
            book.getRemoteUrl() != null -> downloadRemoteBook(book)
            else -> null
        }
        if (restored != null) {
            restored.inputStream(appCtx).getOrNull()?.let {
                book.cacheLocalUri(restored)
                return it
            }
        }
        throw FileNotFoundException("${uri.path} 文件不存在")
    }

    private fun restoreArchiveEntry(book: Book, archive: Uri): Uri {
        val matches = ArchiveUtils.getArchiveFilesName(archive) { File(it).name == book.originName }
        val entry = matches.firstOrNull { it == book.originName } ?: matches.singleOrNull()
            ?: throw FileNotFoundException("无法确定压缩包中的原书籍 ${book.originName}")
        val temp = File(appCtx.cacheDir, "restore-${UUID.randomUUID()}")
        check(temp.mkdir()) { "无法创建解压目录" }
        try {
            val file = ArchiveUtils.deCompress(archive, temp.path) { it == entry }.single()
            return saveBookFile(file.inputStream(), book.originName, book)
        } finally {
            temp.deleteRecursively()
        }
    }

    internal fun restoreBookFile(book: Book, input: InputStream): Uri = if (book.isArchive) {
        restoreArchiveEntry(book, saveBookFile(input, book.archiveName, book))
    } else {
        saveBookFile(input, book.originName, book)
    }

    fun getLastModified(book: Book): Result<Long> {
        return kotlin.runCatching {
            val uri = Uri.parse(book.bookUrl)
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
        val chapters = when {
            book.isEpub -> {
                EpubFile.getChapterList(book)
            }

            book.isUmd -> {
                UmdFile.getChapterList(book)
            }

            book.isPdf -> {
                PdfFile.getChapterList(book)
            }

            book.isMobi -> {
                MobiFile.getChapterList(book)
            }

            else -> {
                TextFile.getChapterList(book, detectChanges)
            }
        }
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
            when {
                book.isEpub -> {
                    EpubFile.getContent(book, chapter)
                }

                book.isUmd -> {
                    UmdFile.getContent(book, chapter)
                }

                book.isPdf -> {
                    PdfFile.getContent(book, chapter)
                }

                book.isMobi -> {
                    MobiFile.getContent(book, chapter)
                }

                else -> {
                    TextFile.getContent(book, chapter)
                }
            }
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
    fun importFile(uri: Uri): Book {
        val file = FileDoc.fromUri(uri, false)
        if (file.size == 0L) throw EmptyFileException("Unexpected empty File")
        val bookUrl = file.toString()
        var book = appDb.bookDao.getBook(bookUrl)
        if (book == null) {
            book = newFileBook(file)
            appDb.bookDao.insert(book)
        } else {
            deleteBook(book, false)
            upBookInfo(book)
            // 触发 isLocalModified
            book.latestChapterTime = 0
            //已有书籍说明是更新,删除原有目录
            appDb.bookChapterDao.delByBook(bookUrl)
        }
        return book
    }

    internal fun newFileBook(file: FileDoc): Book {
        if (file.size == 0L) throw EmptyFileException("Unexpected empty File")
        val (name, author) = analyzeNameAuthor(file.name)
        return Book(
            type = BookType.text or BookType.local,
            bookUrl = file.toString(),
            name = name,
            author = author,
            originName = file.name,
            latestChapterTime = file.lastModified,
            order = appDb.bookDao.minOrder - 1
        ).also(::upBookInfo)
    }

    fun upBookInfo(book: Book) {
        when {
            book.isEpub -> EpubFile.upBookInfo(book)
            book.isUmd -> UmdFile.upBookInfo(book)
            book.isPdf -> PdfFile.upBookInfo(book)
            book.isMobi -> MobiFile.upBookInfo(book)
        }
    }

    /* 导入压缩包内的书籍 */
    fun importArchiveFile(
        archiveFileUri: Uri,
        saveFileName: String? = null,
        filter: ((String) -> Boolean)? = null
    ): List<Book> {
        val archiveFileDoc = FileDoc.fromUri(archiveFileUri, false)
        val files = ArchiveUtils.deCompress(archiveFileDoc, filter = filter)
        if (files.isEmpty()) {
            throw NoStackTraceException(appCtx.getString(R.string.unsupport_archivefile_entry))
        }
        return files.map {
            saveBookFile(FileInputStream(it), saveFileName ?: it.name).let { uri ->
                importFile(uri).apply {
                    //附加压缩包名称 以便解压文件被删后再解压
                    origin = "${BookType.localTag}::${archiveFileDoc.name}"
                    addType(BookType.archive)
                    save()
                }
            }
        }
    }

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
        kotlin.runCatching {
            BookHelp.clearCache(book)
            if (!book.coverUrl.isNullOrEmpty()) {
                FileUtils.delete(book.coverUrl!!)
            }
            if (deleteOriginal) {
                if (book.bookUrl.isContentScheme()) {
                    val uri = Uri.parse(book.bookUrl)
                    DocumentFile.fromSingleUri(appCtx, uri)?.delete()
                } else {
                    FileUtils.delete(book.bookUrl)
                }
            }
        }
    }

    /**
     * 下载在线的文件
     */
    suspend fun saveBookFile(
        str: String,
        fileName: String,
        source: BaseSource? = null,
    ): Uri {
        AppConfig.defaultBookTreeUri
            ?: throw NoBooksDirException()
        val inputStream = when {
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
        return saveBookFile(inputStream, fileName)
    }

    @Throws(SecurityException::class)
    fun saveBookFile(
        inputStream: InputStream,
        fileName: String
    ): Uri = saveBookFile(inputStream, fileName, null)

    private fun saveBookFile(inputStream: InputStream, fileName: String, owner: Book?): Uri {
        inputStream.use {
            val defaultBookTreeUri = AppConfig.defaultBookTreeUri
            if (defaultBookTreeUri.isNullOrBlank()) throw NoBooksDirException()
            val treeUri = Uri.parse(defaultBookTreeUri)
            val safeFileName = File(fileName).name
            if (safeFileName.isBlank() || safeFileName == "." || safeFileName == "..") {
                throw SecurityException("非法文件名")
            }
            return if (treeUri.isContentScheme()) {
                val treeDoc = DocumentFile.fromTreeUri(appCtx, treeUri)!!
                fun target() = treeDoc.findFile(safeFileName)
                    ?: treeDoc.createFile(FileUtils.getMimeType(safeFileName), safeFileName)
                    ?: throw SecurityException("请重新设置书籍保存位置\nPermission Denial")
                if (owner == null) {
                    val doc = target()
                    appCtx.contentResolver.openOutputStream(doc.uri)!!.use { output -> it.copyTo(output) }
                    doc.uri
                } else {
                    stageBookFile(it, appCtx.cacheDir) { staged ->
                        val doc = target()
                        owner.checkLocalTarget(doc.uri)
                        appCtx.contentResolver.openOutputStream(doc.uri, "wt")!!.use { output ->
                            staged.inputStream().use { input -> input.copyTo(output) }
                        }
                        doc.uri
                    }
                }
            } else {
                try {
                    val treeFile = File(treeUri.path!!)
                    val file = File(treeFile, safeFileName)
                    val canonicalRoot = treeFile.canonicalPath + File.separator
                    if (!file.canonicalPath.startsWith(canonicalRoot)) {
                        throw SecurityException("非法文件路径")
                    }
                    if (owner == null) {
                        FileOutputStream(file).use { output -> it.copyTo(output) }
                    } else {
                        val uri = Uri.fromFile(file)
                        owner.checkLocalTarget(uri)
                        stageBookFile(it, treeFile) { staged ->
                            owner.checkLocalTarget(uri)
                            check(staged.renameTo(file)) { "无法替换本地书籍" }
                        }
                    }
                    Uri.fromFile(file)
                } catch (e: FileNotFoundException) {
                    throw SecurityException("请重新设置书籍保存位置\nPermission Denial\n$e").apply {
                        addSuppressed(e)
                    }
                }
            }
        }
    }

    internal inline fun <T> stageBookFile(input: InputStream, dir: File, publish: (File) -> T): T {
        val staged = File.createTempFile("book-recovery", ".tmp", dir)
        try {
            staged.outputStream().use { check(input.copyTo(it) > 0) { "下载书籍为空" } }
            return publish(staged)
        } finally {
            staged.delete()
        }
    }

    fun isOnBookShelf(
        fileName: String
    ): Boolean {
        return appDb.bookDao.hasFile(fileName) == true
    }

    //文件类书源 合并在线书籍信息 在线 > 本地
    fun mergeBook(localBook: Book, onLineBook: Book?): Book {
        onLineBook ?: return localBook
        localBook.name = onLineBook.name.ifBlank { localBook.name }
        localBook.author = onLineBook.author.ifBlank { localBook.author }
        localBook.coverUrl = onLineBook.coverUrl
        localBook.intro =
            if (onLineBook.intro.isNullOrBlank()) localBook.intro else onLineBook.intro
        localBook.save()
        return localBook
    }

    private fun downloadRemoteBook(localBook: Book): Uri? {
        val webDavUrl = localBook.getRemoteUrl()
        if (webDavUrl.isNullOrBlank()) throw NoStackTraceException("Book file is not webDav File")
        try {
            AppConfig.defaultBookTreeUri
                ?: throw NoBooksDirException()
            // 兼容旧版链接
            val webdav: WebDav = kotlin.runCatching {
                WebDav.fromPath(webDavUrl)
            }.getOrElse {
                AppWebDav.authorization?.let { WebDav(webDavUrl, it) }
                    ?: throw WebDavException("Unexpected defaultBookWebDav")
            }
            val inputStream = runBlocking {
                webdav.downloadInputStream()
            }
            return restoreBookFile(localBook, inputStream)
        } catch (e: Exception) {
            e.printOnDebug()
            AppLog.put("自动下载webDav书籍失败", e)
            return null
        }
    }

}
