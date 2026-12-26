package com.farfarfun.funread.help.book

import android.graphics.BitmapFactory
import android.os.ParcelFileDescriptor
import android.util.AtomicFile
import androidx.documentfile.provider.DocumentFile
import com.script.rhino.runScriptWithContext
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.ImageUtils
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.StringUtils
import com.farfarfun.funread.utils.SvgUtils
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.exists
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.getFile
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.onEachParallel
import com.farfarfun.funread.utils.postEvent
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import splitties.init.appCtx
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.locks.ReentrantReadWriteLock
import java.util.zip.ZipFile
import kotlin.concurrent.read
import kotlin.concurrent.write
import kotlin.coroutines.coroutineContext

@Suppress("unused", "ConstPropertyName")
object BookHelp {
    private val downloadDir: File = appCtx.externalFiles
    private const val cacheFolderName = "book_cache"
    private const val cacheImageFolderName = "images"
    private const val cacheEpubFolderName = "epub"
    private val downloadImages = ConcurrentHashMap<String, Mutex>()

    val cachePath = FileUtils.getPath(downloadDir, cacheFolderName)
    internal val chapterLock = ReentrantReadWriteLock()

    private fun currentChapter(book: Book, chapter: BookChapter): Boolean {
        if (chapter.bookUrl != book.bookUrl) return false
        val dao = appDb.bookChapterDao
        val row = dao.getChapter(book.bookUrl, chapter.index)
            ?: return (!book.isLocal || appDb.bookDao.has(book.bookUrl)) && dao.getChapterCount(book.bookUrl) == 0
        return row.url == chapter.url && row.title == chapter.title &&
            (!book.isLocalTxt || (row.start == chapter.start && row.end == chapter.end))
    }

    fun clearCache(book: Book) {
        val filePath = FileUtils.getPath(downloadDir, cacheFolderName, book.getFolderName())
        chapterLock.write { FileUtils.delete(filePath) }
    }

    fun updateCacheFolder(oldBook: Book, newBook: Book) {
        val oldFolderName = oldBook.getFolderNameNoCache()
        val newFolderName = newBook.getFolderNameNoCache()
        if (oldFolderName == newFolderName) return
        val oldFolderPath = FileUtils.getPath(
            downloadDir,
            cacheFolderName,
            oldFolderName
        )
        val newFolderPath = FileUtils.getPath(
            downloadDir,
            cacheFolderName,
            newFolderName
        )
        chapterLock.write { FileUtils.move(oldFolderPath, newFolderPath) }
    }

    /**
     * 清除已删除书的缓存 解压缓存
     */
    suspend fun clearInvalidCache() {
        withContext(IO) {
            val bookFolderNames = hashSetOf<String>()
            val originNames = hashSetOf<String>()
            appDb.bookDao.all.forEach {
                clearComicCache(it)
                bookFolderNames.add(it.getFolderName())
                if (it.isEpub) originNames.add(it.originName)
            }
            downloadDir.getFile(cacheFolderName)
                .listFiles()?.forEach { bookFile ->
                    if (!bookFolderNames.contains(bookFile.name)) {
                        FileUtils.delete(bookFile.absolutePath)
                    }
                }
            downloadDir.getFile(cacheEpubFolderName)
                .listFiles()?.forEach { epubFile ->
                    if (!originNames.contains(epubFile.name)) {
                        FileUtils.delete(epubFile.absolutePath)
                    }
                }
            FileUtils.delete(ArchiveUtils.TEMP_PATH)
            val filesDir = appCtx.filesDir
            FileUtils.delete("$filesDir/shareBookSource.json")
            FileUtils.delete("$filesDir/shareRssSource.json")
            FileUtils.delete("$filesDir/books.json")
        }
    }

    //清除已经看过的漫画数据
    private fun clearComicCache(book: Book) {
        //只处理漫画
        //为0的时候，不清除已缓存数据
        if (!book.isImage || AppConfig.imageRetainNum == 0) {
            return
        }
        //向前保留设定数量，向后保留预下载数量
        val startIndex = book.durChapterIndex - AppConfig.imageRetainNum
        val endIndex = book.durChapterIndex + AppConfig.preDownloadNum
        val chapterList = appDb.bookChapterDao.getChapterList(book.bookUrl, startIndex, endIndex)
        val imgNames = hashSetOf<String>()
        //获取需要保留章节的图片信息
        chapterList.forEach {
            val content = getContent(book, it)
            if (content != null) {
                for ((_, _, src) in AppPattern.images(content)) {
                    val mSrc = NetworkUtils.getAbsoluteURL(it.url, src)
                    imgNames.add("${MD5Utils.md5Encode16(mSrc)}.${getImageSuffix(mSrc)}")
                }
            }
        }
        downloadDir.getFile(
            cacheFolderName,
            book.getFolderName(),
            cacheImageFolderName
        ).listFiles()?.forEach { imgFile ->
            if (!imgNames.contains(imgFile.name)) {
                imgFile.delete()
            }
        }
    }

    suspend fun saveContent(
        bookSource: BookSource,
        book: Book,
        bookChapter: BookChapter,
        content: String
    ) {
        try {
            saveText(book, bookChapter, content)
            //saveImages(bookSource, book, bookChapter, content)
            postEvent(EventBus.SAVE_CONTENT, Pair(book, bookChapter))
        } catch (e: Exception) {
            e.printStackTrace()
            AppLog.put("保存正文失败 ${book.name} ${bookChapter.title}", e)
        }
    }

    fun saveText(
        book: Book,
        bookChapter: BookChapter,
        content: String
    ) {
        if (content.isEmpty()) return
        val bytes = content.toByteArray()
        val target = downloadDir.getFile(cacheFolderName, book.getFolderName(), bookChapter.getFileName())
        appDb.runInTransaction {
            check(currentChapter(book, bookChapter)) { "目录已变化，不能覆盖其他章节" }
            chapterLock.write {
                check(!target.exists() || target.isFile) { "无效的章节缓存路径" }
                val file = AtomicFile(target)
                val output = file.startWrite()
                try {
                    output.write(bytes)
                    file.finishWrite(output)
                } catch (error: Throwable) {
                    file.failWrite(output)
                    throw error
                }
                check(file.readFully().contentEquals(bytes)) { "保存章节缓存失败" }
            }
            if (book.isOnLineTxt && AppConfig.tocCountWords) {
                val wordCount = StringUtils.wordCountFormat(content.length)
                bookChapter.wordCount = wordCount
                appDb.bookChapterDao.upWordCount(bookChapter.bookUrl, bookChapter.url, wordCount)
            }
        }
    }

    fun flowImages(bookChapter: BookChapter, content: String): Flow<String> {
        return flow {
            for ((_, _, src) in AppPattern.images(content)) {
                val mSrc = NetworkUtils.getAbsoluteURL(bookChapter.url, src)
                emit(mSrc)
            }
        }
    }

    suspend fun saveImages(
        bookSource: BookSource,
        book: Book,
        bookChapter: BookChapter,
        content: String,
        concurrency: Int = AppConfig.threadCount
    ) = coroutineScope {
        flowImages(bookChapter, content).onEachParallel(concurrency) { mSrc ->
            saveImage(bookSource, book, mSrc, bookChapter)
        }.collect()
    }

    suspend fun saveImage(
        bookSource: BookSource?,
        book: Book,
        src: String,
        chapter: BookChapter? = null
    ) {
        if (isImageExist(book, src)) {
            return
        }
        val mutex = synchronized(this) {
            downloadImages.getOrPut(src) { Mutex() }
        }
        mutex.lock()
        try {
            if (isImageExist(book, src)) {
                return
            }
            val analyzeUrl = AnalyzeUrl(
                src, source = bookSource, coroutineContext = coroutineContext
            )
            val bytes = analyzeUrl.getByteArrayAwait()
            //某些图片被加密，需要进一步解密
            runScriptWithContext {
                ImageUtils.decode(
                    src, bytes, isCover = false, bookSource, book
                )
            }?.let {
                if (!checkImage(it)) {
                    // 如果部分图片失效，每次进入正文都会花很长时间再次获取图片数据
                    // 所以无论如何都要将数据写入到文件里
                    // throw NoStackTraceException("数据异常")
                    AppLog.put("${book.name} ${chapter?.title} 图片 $src 下载错误 数据异常")
                }
                writeImage(book, src, it)
            }
        } catch (e: Exception) {
            coroutineContext.ensureActive()
            val msg = "${book.name} ${chapter?.title} 图片 $src 下载失败\n${e.localizedMessage}"
            AppLog.put(msg, e)
        } finally {
            downloadImages.remove(src)
            mutex.unlock()
        }
    }

    fun getImage(book: Book, src: String): File {
        return downloadDir.getFile(
            cacheFolderName,
            book.getFolderName(),
            cacheImageFolderName,
            "${MD5Utils.md5Encode16(src)}.${getImageSuffix(src)}"
        )
    }

    @Synchronized
    fun writeImage(book: Book, src: String, bytes: ByteArray) {
        getImage(book, src).createFileIfNotExist().writeBytes(bytes)
    }

    @Synchronized
    fun isImageExist(book: Book, src: String): Boolean {
        return getImage(book, src).exists()
    }

    fun getImageSuffix(src: String): String {
        return UrlUtil.getSuffix(src, "jpg")
    }

    @Throws(IOException::class, FileNotFoundException::class)
    fun getEpubFile(book: Book): ZipFile {
        val uri = book.getLocalUri()
        if (uri.isContentScheme()) {
            FileUtils.createFolderIfNotExist(downloadDir, cacheEpubFolderName)
            val path = FileUtils.getPath(downloadDir, cacheEpubFolderName, book.originName)
            val file = File(path)
            val doc = DocumentFile.fromSingleUri(appCtx, uri)
                ?: throw IOException("文件不存在")
            if (!file.exists() || doc.lastModified() > book.latestChapterTime) {
                LocalBook.getBookInputStream(book).use { inputStream ->
                    FileOutputStream(file).use { outputStream ->
                        inputStream.copyTo(outputStream)
                    }
                }
            }
            return ZipFile(file)
        }
        return ZipFile(uri.path)
    }

    /**
     * 获取本地书籍文件的ParcelFileDescriptor
     *
     * @param book
     * @return
     */
    @Throws(IOException::class, FileNotFoundException::class)
    fun getBookPFD(book: Book): ParcelFileDescriptor? {
        val uri = book.getLocalUri()
        return if (uri.isContentScheme()) {
            appCtx.contentResolver.openFileDescriptor(uri, "r")
        } else {
            ParcelFileDescriptor.open(File(uri.path!!), ParcelFileDescriptor.MODE_READ_ONLY)
        }
    }

    fun getChapterFiles(book: Book): HashSet<String> = chapterLock.read {
        val localText = book.isLocalTxt
        File(cachePath, book.getFolderName()).list().orEmpty().mapNotNullTo(hashSetOf()) {
            when {
                it.startsWith(".toc-") -> null
                it.endsWith(".nr") -> it
                localText -> null
                it.endsWith(".nb.bak") -> it.removeSuffix(".bak")
                it.endsWith(".nb") -> it
                else -> null
            }
        }
    }

    /**
     * 检测该章节是否下载
     */
    fun hasContent(book: Book, bookChapter: BookChapter): Boolean {
        return if (book.isLocalTxt ||
            bookChapter.isVolumePlaceholder()
        ) {
            true
        } else {
            val file = downloadDir.getFile(cacheFolderName, book.getFolderName(), bookChapter.getFileName())
            chapterLock.read { file.isFile || File(file.path + ".bak").isFile } &&
                currentChapter(book, bookChapter)
        }
    }

    /**
     * 检测图片是否下载
     */
    fun hasImageContent(book: Book, bookChapter: BookChapter): Boolean {
        if (!hasContent(book, bookChapter)) {
            return false
        }
        var ret = true
        val op = BitmapFactory.Options()
        op.inJustDecodeBounds = true
        getContent(book, bookChapter)?.let {
            for ((_, _, src) in AppPattern.images(it)) {
                val image = getImage(book, src)
                if (!image.exists()) {
                    ret = false
                    continue
                }
                BitmapFactory.decodeFile(image.absolutePath, op)
                if (op.outWidth < 1 && op.outHeight < 1) {
                    if (SvgUtils.getSize(image.absolutePath) != null) {
                        continue
                    }
                    ret = false
                    image.delete()
                }
            }
        }
        return ret
    }

    private fun checkImage(bytes: ByteArray): Boolean {
        val op = BitmapFactory.Options()
        op.inJustDecodeBounds = true
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, op)
        if (op.outWidth < 1 && op.outHeight < 1) {
            return SvgUtils.getSize(ByteArrayInputStream(bytes)) != null
        }
        return true
    }

    private fun readCache(file: File): String? {
        val backup = File(file.path + ".bak")
        chapterLock.read {
            if (!backup.isFile) return if (file.isFile) file.readText() else null
        }
        // AtomicFile may restore an interrupted write. Recheck after switching to the exclusive lock.
        return chapterLock.write {
            if (backup.isFile) AtomicFile(file).openRead().bufferedReader().use { it.readText() }
            else if (file.isFile) file.readText() else null
        }
    }

    /**
     * 读取章节内容
     */
    fun getContent(book: Book, bookChapter: BookChapter): String? = getContent(book, bookChapter, strict = false)

    fun getContent(book: Book, bookChapter: BookChapter, strict: Boolean): String? {
        val file = downloadDir.getFile(
            cacheFolderName,
            book.getFolderName(),
            bookChapter.getFileName()
        )
        val cached = readCache(file)
        if ((cached != null || book.isLocal) && !currentChapter(book, bookChapter)) return null
        if (cached != null) return cached.takeIf { it.isNotEmpty() }
        if (book.isLocal) {
            val string = LocalBook.getContent(book, bookChapter, strict)
            if (string != null && book.isEpub) {
                saveText(book, bookChapter, string)
            }
            return string
        }
        return null
    }

    /**
     * 删除章节内容
     */
    fun delContent(book: Book, bookChapter: BookChapter) {
        appDb.runInTransaction {
            if (currentChapter(book, bookChapter)) chapterLock.write {
                AtomicFile(downloadDir.getFile(cacheFolderName, book.getFolderName(), bookChapter.getFileName())).delete()
            }
        }
    }

    /**
     * 设置是否禁用正文的去除重复标题,针对单个章节
     */
    fun setRemoveSameTitle(book: Book, bookChapter: BookChapter, removeSameTitle: Boolean) {
        val fileName = bookChapter.getFileName("nr")
        val file = downloadDir.getFile(cacheFolderName, book.getFolderName(), fileName)
        appDb.runInTransaction {
            check(currentChapter(book, bookChapter)) { "目录已变化，不能覆盖其他章节" }
            val markers = ContentProcessor.get(book).removeSameTitleCache
            chapterLock.write {
                if (removeSameTitle) {
                    check(!file.exists() || file.delete()) { "无法删除章节标记" }
                    markers.remove(fileName)
                } else {
                    file.createFileIfNotExist()
                    markers.add(fileName)
                }
            }
        }
    }

    /**
     * 获取是否去除重复标题
     */
    fun removeSameTitle(book: Book, bookChapter: BookChapter): Boolean = chapterLock.read {
        !downloadDir.exists(cacheFolderName, book.getFolderName(), bookChapter.getFileName("nr"))
    }

    /**
     * 格式化书名
     */
    fun formatBookName(name: String): String {
        return AppPattern.stripCredit(name, author = false).trim { it <= ' ' }
    }

    /**
     * 格式化作者
     */
    fun formatBookAuthor(author: String): String {
        return AppPattern.stripCredit(author, author = true).trim { it <= ' ' }
    }

    fun getDurChapter(
        oldDurChapterIndex: Int,
        oldDurChapterName: String?,
        newChapterList: List<BookChapter>,
        oldChapterListSize: Int = 0
    ): Int {
        return ChapterMatcher.getDurChapter(
            oldDurChapterIndex, oldDurChapterName, newChapterList, oldChapterListSize
        )
    }

    fun getDurChapter(
        oldBook: Book,
        newChapterList: List<BookChapter>
    ): Int {
        return oldBook.run {
            getDurChapter(durChapterIndex, durChapterTitle, newChapterList, totalChapterNum)
        }
    }
}
