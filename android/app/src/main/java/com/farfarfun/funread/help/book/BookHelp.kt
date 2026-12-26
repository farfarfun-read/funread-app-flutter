package com.farfarfun.funread.help.book

import android.graphics.BitmapFactory
import android.os.ParcelFileDescriptor
import android.util.AtomicFile
import androidx.documentfile.provider.DocumentFile
import com.script.rhino.runScriptWithContext
import com.farfarfun.funread.api.ChapterCache
import com.farfarfun.funread.api.clearUnusedBookCaches
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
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
import com.farfarfun.funread.utils.SvgUtils
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.getFile
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.onEachParallel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.sync.Mutex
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

    suspend fun clearInvalidCache() = clearUnusedBookCaches()

    internal fun retainImages(book: Book, names: Set<String>) {
        downloadDir.getFile(cacheFolderName, book.getFolderName(), cacheImageFolderName)
            .listFiles()?.forEach { if (it.name !in names) it.delete() }
    }

    internal fun retainFolders(books: Set<String>, epubs: Set<String>) {
        fun retain(root: String, names: Set<String>) {
            downloadDir.getFile(root).listFiles()?.forEach {
                if (it.name !in names) FileUtils.delete(it.absolutePath)
            }
        }
        chapterLock.write { retain(cacheFolderName, books) }
        retain(cacheEpubFolderName, epubs)
        FileUtils.delete(ArchiveUtils.TEMP_PATH)
        for (file in listOf("shareBookSource.json", "shareRssSource.json", "books.json")) {
            FileUtils.delete(File(appCtx.filesDir, file).absolutePath)
        }
    }

    @Suppress("UNUSED_PARAMETER")
    suspend fun saveContent(bookSource: BookSource, book: Book, bookChapter: BookChapter, content: String) =
        ChapterCache(book, bookChapter).downloaded(content)

    fun saveText(book: Book, bookChapter: BookChapter, content: String) =
        ChapterCache(book, bookChapter).save(content)

    internal fun writeCache(target: File, bytes: ByteArray) {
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

    fun hasContent(book: Book, bookChapter: BookChapter) = ChapterCache(book, bookChapter).hasContent()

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

    internal fun readCache(file: File): String? {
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

    fun getContent(book: Book, bookChapter: BookChapter): String? = getContent(book, bookChapter, strict = false)

    fun getContent(book: Book, bookChapter: BookChapter, strict: Boolean) =
        ChapterCache(book, bookChapter).read(strict)

    fun delContent(book: Book, bookChapter: BookChapter) = ChapterCache(book, bookChapter).delete()

    fun setRemoveSameTitle(book: Book, bookChapter: BookChapter, removeSameTitle: Boolean) =
        ChapterCache(book, bookChapter).setRemoveSameTitle(removeSameTitle)

    fun removeSameTitle(book: Book, bookChapter: BookChapter) = ChapterCache(book, bookChapter).removeSameTitle()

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
