package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.getExportFileName
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.HtmlFormatter
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.find
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.mapAsync
import com.farfarfun.funread.utils.mapAsyncIndexed
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.collectIndexed
import com.farfarfun.funread.utils.GSON
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.nio.charset.Charset
import kotlin.coroutines.coroutineContext
import com.farfarfun.funread.utils.normalizeFileName
import java.io.File
import java.util.UUID
import java.util.concurrent.Callable
import kotlinx.coroutines.flow.asFlow

internal class ExportConfig(
    val path: String,
    val type: String,
    val epubSize: Int = 1,
    val epubScope: String? = null
) {
    init {
        require(path.isNotBlank() && type in listOf("txt", "epub"))
        require(epubScope.isNullOrBlank() || (type == "epub" && epubSize > 0 && validExportScope(epubScope)))
    }
}

internal suspend fun exportBook(
    url: String, config: ExportConfig, started: (Book) -> Unit, progress: (Int) -> Unit
) {
    val original = checkNotNull(editedBook(url)) { "获取${url}书籍出错" }
    val saved = if (original.isLocal && (original.isLocalModified() ||
            appDb.bookChapterDao.getChapterCount(url) == 0)) {
        reloadLocalDirectory(original, original).also { ReadBook.onChapterListUpdated(it, previous = original) }
    } else original
    val (book, chapters) = appDb.runInTransaction(Callable {
        currentToc(saved) to detailChapters(saved.bookUrl)
    })
    started(book)
    BookExport(book, config, progress).write(chapters)
}

private class BookExport(
    private val book: Book, private val config: ExportConfig, private val progress: (Int) -> Unit
) {
    private val useReplace = AppConfig.exportUseReplace && book.getUseReplaceRule()
    private val includeTitle = !AppConfig.exportNoChapterName
    private val pictures = AppConfig.exportPictureFile
    private val upload = AppConfig.exportToWebDav
    private val contentProcessor = ContentProcessor.get(book.name, book.origin)
    private val threads = if (AppConfig.parallelExportBook) AppConst.MAX_THREAD else 1
    private val destination = FileDoc.fromDir(config.path)
    private val stagedImages = linkedMapOf<File, List<String>>()

    suspend fun write(chapters: List<BookChapter>) {
        val temp = File(appCtx.cacheDir, "export-${UUID.randomUUID()}")
        check(temp.mkdir())
        try {
            val files = if (config.type == "epub") exportEpub(temp, chapters) else listOf(exportTxt(temp, chapters))
            val targets = publishExports(config.path, files, coroutineContext, stagedImages) {
                currentToc(book)
                check(!book.isLocalModified()) { "本地文件已变更" }
            }
            if (upload) for (file in targets) {
                coroutineContext.ensureActive()
                AppWebDav.exportWebDav(file.uri, file.name)
            }
        } finally {
            temp.deleteRecursively()
        }
    }

    private data class SrcData(val chapterTitle: String, val index: Int, val src: String)

    private suspend fun exportTxt(temp: File, chapters: List<BookChapter>): File {
        val file = File(temp, book.getExportFileName("txt"))
        file.bufferedWriter(Charset.forName(AppConfig.exportCharset)).use { writer ->
            val author = appCtx.getString(R.string.author_show, book.getRealAuthor())
            val intro = appCtx.getString(R.string.intro_show, "\n" + HtmlFormatter.format(book.getDisplayIntro()))
            writer.write("${book.name}\n$author\n$intro")
            chapters.asFlow().mapAsync(threads) { getExportData(it) }.collectIndexed { index, (text, images) ->
                writer.write(text)
                for (image in images.orEmpty()) {
                    coroutineContext.ensureActive()
                    val source = BookHelp.getImage(book, image.src)
                    if (!source.isFile) continue
                    val folders = listOf("${book.name}_${book.author}".normalizeFileName(), "images",
                        image.chapterTitle.normalizeFileName())
                    folders.forEach(::safeImportName)
                    val name = "${image.index}-${MD5Utils.md5Encode16(image.src)}.jpg"
                    val staged = File(File(temp, index.toString()), name)
                    source.copyTo(staged, overwrite = true)
                    stagedImages[staged] = folders
                }
                progress(index)
            }
        }
        return file
    }

    private fun getExportData(
        chapter: BookChapter
    ): Pair<String, ArrayList<SrcData>?> {
        val content = BookHelp.getContent(book, chapter)
        val content1 = contentProcessor
            .getContent(
                book,
                // 不导出vip标识
                chapter.apply { isVip = false },
                content ?: if (chapter.isVolume) "" else "null",
                includeTitle = includeTitle,
                useReplace = useReplace,
                chineseConvert = false,
                reSegment = false
            ).toString()
        if (!pictures || content == null) return "\n\n$content1" to null
        val images = arrayListOf<SrcData>()
        content.forEachExportImage { index, _, _, raw ->
            images.add(SrcData(chapter.title, index, NetworkUtils.getAbsoluteURL(chapter.url, raw)))
        }
        return "\n\n$content1" to images
    }

    private suspend fun exportEpub(temp: File, chapters: List<BookChapter>): List<File> {
        val scope = config.epubScope
        val split = !scope.isNullOrBlank()
        val volumes = if (split) exportVolumes(checkNotNull(scope), chapters.size, config.epubSize)
            else listOf(IntArray(chapters.size) { it })
        val selected = volumes.sumOf { it.size }
        require(selected > 0) { "未选择可导出的章节" }
        val names = volumes.indices.map {
            book.getExportFileName("epub", if (split) it + 1 else null)
        }
        require(names.distinct().size == names.size) { "分卷文件名重复" }
        val context = coroutineContext
        var completed = 0
        return volumes.mapIndexed { volume, indices ->
            context.ensureActive()
            val file = File(temp, names[volume])
            EpubOutput(file).use { epub ->
                setCover(epub)
                val template = setAssets(destination, epub)
                indices.asFlow().mapAsyncIndexed(threads) { index, chapterIndex ->
                    val chapter = chapters[chapterIndex]
                    val content = BookHelp.getContent(book, chapter)
                    val (text, resources) = fixPic(content ?: if (chapter.isVolume) "" else "null", chapter)
                    chapter.isVip = false
                    val body = contentProcessor.getContent(book, chapter, text, includeTitle = false,
                        useReplace = useReplace, chineseConvert = false, reSegment = false).toString()
                    val title = chapter.getDisplayTitle(contentProcessor.getTitleReplaceRules(), useReplace = useReplace)
                    ExportChapter(title, chapterResource(title, body, template, "Text/chapter_$index.html"), resources, chapter)
                }.collectIndexed { index, (title, resource, images, chapter) ->
                    for (image in images) {
                        context.ensureActive()
                        epub.add(image)
                    }
                    epub.add(resource, title, !split && chapter.isVolume)
                    progress(if (split) NativeCore.exportProgress(book.totalChapterNum, selected, completed,
                        index + 1, 1, 1) else index)
                }
                context.ensureActive()
                val date = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).format(Date())
                epub.finish(GSON.toJson(listOf(book.name, book.getRealAuthor(), book.getDisplayIntro().orEmpty(),
                    date, UUID.randomUUID().toString())).toByteArray())
            }
            completed += indices.size
            file
        }
    }

    private fun setAssets(doc: FileDoc, output: EpubOutput): String {
        fun page(title: String, model: String, href: String) {
            output.add(publicResource(book.name, book.getRealAuthor(), book.getDisplayIntro(), book.kind,
                book.wordCount, model, href), title)
        }
        val custom = doc.find("Asset")
        if (custom == null) {
            fun asset(name: String) = appCtx.assets.open("epub/$name").use { it.readBytes() }
            for (name in listOf("fonts.css", "main.css")) output.add(Resource(asset(name), "Styles/$name"))
            output.add(Resource(asset("logo.png"), "Images/logo.png"))
            page(appCtx.getString(R.string.img_cover), asset("cover.html").decodeToString(), "Text/cover.html")
            page(appCtx.getString(R.string.book_intro), asset("intro.html").decodeToString(), "Text/intro.html")
            return asset("chapter.html").decodeToString()
        }
        var template: String? = null
        for (folder in checkNotNull(custom.list())) {
            safeImportName(folder.name)
            if (!folder.isDir) {
                output.add(Resource(folder.readBytes(), folder.name))
                continue
            }
            val text = folder.name == "Text"
            val files = checkNotNull(folder.list())
            val ordered = if (text) files.sortedWith { a, b -> a.name.cnCompare(b.name) } else files
            for (file in ordered) {
                if (file.isDir) continue
                safeImportName(file.name)
                val href = "${folder.name}/${file.name}"
                when {
                    text && (file.name.equals("chapter.html", true) || file.name.equals("chapter.xhtml", true)) ->
                        template = file.readText()
                    text && file.name.endsWith("html", true) ->
                        page(FileUtils.getNameExcludeExtension(file.name), file.readText(), href)
                    else -> output.add(Resource(file.readBytes(), href))
                }
            }
        }
        return requireNotNull(template) { "EPUB 模板缺少 Text/chapter.html 或 Text/chapter.xhtml" }
    }

    private suspend fun setCover(output: EpubOutput) {
        val path = book.getDisplayCover()?.takeIf { it.isNotBlank() } ?: return
        val data = try {
            Artwork.bytes(path)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            AppLog.put("获取书籍封面出错\n${e.localizedMessage}", e)
            return
        }
        output.add(Resource(data, "Images/cover.jpg"))
    }

    private data class ExportChapter(
        val title: String,
        val chapterResource: Resource,
        val resources: ArrayList<Resource>,
        val chapter: BookChapter
    )

    private fun fixPic(
        content: String,
        chapter: BookChapter
    ): Pair<String, ArrayList<Resource>> {
        val resources = arrayListOf<Resource>()
        val data = content.epubImageLinks { raw ->
            val src = NetworkUtils.getAbsoluteURL(chapter.url, raw)
            val name = "${MD5Utils.md5Encode16(src)}.${BookHelp.getImageSuffix(src)}"
            val href = "Images/$name"
            val file = BookHelp.getImage(book, src)
            if (file.isFile) resources.add(Resource(null, href, file))
            src to href
        }
        return data to resources
    }
}
