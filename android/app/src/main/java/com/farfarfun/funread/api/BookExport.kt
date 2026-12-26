package com.farfarfun.funread.api

import com.bumptech.glide.Glide
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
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
import com.farfarfun.funread.utils.delete
import com.farfarfun.funread.utils.find
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.mapAsync
import com.farfarfun.funread.utils.mapAsyncIndexed
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.collectIndexed
import me.ag2s.epublib.domain.Author
import me.ag2s.epublib.domain.Date
import me.ag2s.epublib.domain.EpubBook
import me.ag2s.epublib.domain.FileResourceProvider
import me.ag2s.epublib.domain.LazyResource
import me.ag2s.epublib.domain.LazyResourceProvider
import me.ag2s.epublib.domain.Metadata
import me.ag2s.epublib.domain.Resource
import me.ag2s.epublib.domain.TOCReference
import me.ag2s.epublib.epub.EpubWriter
import me.ag2s.epublib.epub.EpubWriterProcessor
import splitties.init.appCtx
import java.nio.charset.Charset
import kotlin.coroutines.coroutineContext
import com.farfarfun.funread.utils.createFolderIfNotExist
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

    suspend fun write(chapters: List<BookChapter>) {
        val temp = File(appCtx.cacheDir, "export-${UUID.randomUUID()}")
        check(temp.mkdir())
        try {
            val files = if (config.type == "epub") exportEpub(temp, chapters) else listOf(exportTxt(temp, chapters))
            val targets = publishExports(config.path, files, coroutineContext) {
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
        val file = File(temp, book.getExportFileName("txt").normalizeFileName())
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
                    val folder = image.chapterTitle.normalizeFileName()
                    require(folder.isNotBlank() && folder != "." && folder != "..")
                    val target = destination.createFolderIfNotExist(
                        "${book.name}_${book.author}".normalizeFileName(), "images", folder)
                    val staged = File(temp, "${image.index}-${MD5Utils.md5Encode16(image.src)}.jpg")
                    source.copyTo(staged, overwrite = true)
                    publishExports(target.toString(), listOf(staged), coroutineContext) { currentToc(book) }
                    staged.delete()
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
        if (pictures) {
            //txt导出图片文件
            val srcList = arrayListOf<SrcData>()
            content?.split("\n")?.forEachIndexed { index, text ->
                for (image in AppPattern.images(text)) {
                    val src = NetworkUtils.getAbsoluteURL(chapter.url, image.src)
                    srcList.add(SrcData(chapter.title, index, src))
                }
            }
            return Pair("\n\n$content1", srcList)
        } else {
            return Pair("\n\n$content1", null)
        }
    }

    private suspend fun exportEpub(temp: File, chapters: List<BookChapter>): List<File> {
        val scope = config.epubScope
        val split = !scope.isNullOrBlank()
        val volumes = if (split) exportVolumes(checkNotNull(scope), chapters.size, config.epubSize)
            else listOf(IntArray(chapters.size) { it })
        val selected = volumes.sumOf { it.size }
        require(selected > 0) { "未选择可导出的章节" }
        val names = volumes.indices.map {
            if (split) book.getExportFileName("epub", it + 1) else book.getExportFileName("epub").normalizeFileName()
        }
        require(names.distinct().size == names.size) { "分卷文件名重复" }
        val context = coroutineContext
        var completed = 0
        return volumes.mapIndexed { volume, indices ->
            context.ensureActive()
            val epub = EpubBook().apply { version = "2.0" }
            setEpubMetadata(epub)
            setCover(epub)
            val template = setAssets(destination, epub)
            var parent: TOCReference? = null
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
                epub.resources.addAll(images)
                when {
                    split -> epub.addSection(title, resource)
                    chapter.isVolume -> parent = epub.addSection(title, resource)
                    parent != null -> epub.addSection(parent, title, resource)
                    else -> epub.addSection(title, resource)
                }
                progress(if (split) (book.totalChapterNum * (completed + (index + 1) / 2.0) / selected).toInt() else index)
            }
            val file = File(temp, names[volume])
            file.outputStream().buffered().use { out ->
                val writer = EpubWriter()
                writer.setCallback(object : EpubWriterProcessor.Callback {
                    override fun onProgressing(total: Int, progress: Int) {
                        context.ensureActive()
                        if (split && total > 0) {
                            val done = completed + indices.size * (1.0 + progress.toDouble() / total) / 2
                            this@BookExport.progress((book.totalChapterNum * done / selected).toInt())
                        }
                    }
                })
                writer.write(epub, out)
            }
            completed += indices.size
            file
        }
    }

    private fun setAssets(doc: FileDoc, epubBook: EpubBook): String {
        val customPath = doc.find("Asset")
        val contentModel = if (customPath == null) {//使用内置模板
            setAssets(epubBook)
        } else {//外部模板
            setAssetsExternal(customPath, epubBook)
        }

        return contentModel
    }

    private fun setAssetsExternal(doc: FileDoc, epubBook: EpubBook): String {
        var contentModel = ""
        doc.list()!!.forEach { folder ->
            if (folder.isDir && folder.name == "Text") {
                folder.list()!!.sortedWith { o1, o2 ->
                    o1.name.cnCompare(o2.name)
                }.forEach loop@{ file ->
                    if (file.isDir) {
                        return@loop
                    }
                    when {
                        //正文模板
                        file.name.equals("chapter.html", true)
                                || file.name.equals("chapter.xhtml", true) -> {
                            contentModel = file.readText()
                        }
                        //封面等其他模板
                        file.name.endsWith("html", true) -> {
                            epubBook.addSection(
                                FileUtils.getNameExcludeExtension(file.name),
                                publicResource(
                                    book.name,
                                    book.getRealAuthor(),
                                    book.getDisplayIntro(),
                                    book.kind,
                                    book.wordCount,
                                    file.readText(),
                                    "${folder.name}/${file.name}"
                                )
                            )
                        }
                        //其他格式文件当做资源文件
                        else -> {
                            epubBook.resources.add(
                                Resource(
                                    file.readBytes(),
                                    "${folder.name}/${file.name}"
                                )
                            )
                        }
                    }
                }
            } else if (folder.isDir) {
                //资源文件
                folder.list()!!.forEach loop2@{
                    if (it.isDir) {
                        return@loop2
                    }
                    epubBook.resources.add(
                        Resource(
                            it.readBytes(),
                            "${folder.name}/${it.name}"
                        )
                    )
                }
            } else {//Asset下面的资源文件
                epubBook.resources.add(
                    Resource(
                        folder.readBytes(),
                        folder.name
                    )
                )
            }
        }
        return contentModel
    }

    private fun setAssets(epubBook: EpubBook): String {
        epubBook.resources.add(
            Resource(
                appCtx.assets.open("epub/fonts.css").use { it.readBytes() },
                "Styles/fonts.css"
            )
        )
        epubBook.resources.add(
            Resource(
                appCtx.assets.open("epub/main.css").use { it.readBytes() },
                "Styles/main.css"
            )
        )
        epubBook.resources.add(
            Resource(
                appCtx.assets.open("epub/logo.png").use { it.readBytes() },
                "Images/logo.png"
            )
        )
        epubBook.addSection(
            appCtx.getString(R.string.img_cover),
            publicResource(
                book.name,
                book.getRealAuthor(),
                book.getDisplayIntro(),
                book.kind,
                book.wordCount,
                String(appCtx.assets.open("epub/cover.html").use { it.readBytes() }),
                "Text/cover.html"
            )
        )
        epubBook.addSection(
            appCtx.getString(R.string.book_intro),
            publicResource(
                book.name,
                book.getRealAuthor(),
                book.getDisplayIntro(),
                book.kind,
                book.wordCount,
                String(appCtx.assets.open("epub/intro.html").use { it.readBytes() }),
                "Text/intro.html"
            )
        )
        return String(appCtx.assets.open("epub/chapter.html").use { it.readBytes() })
    }

    private fun setCover(epubBook: EpubBook) {
        kotlin.runCatching {
            val file = Glide.with(appCtx)
                .asFile()
                .load(book.getDisplayCover())
                .submit()
                .get()
            val provider = LazyResourceProvider { _ ->
                file.inputStream()
            }
            epubBook.coverImage = LazyResource(provider, "Images/cover.jpg")
        }.onFailure {
            AppLog.put("获取书籍封面出错\n${it.localizedMessage}", it)
        }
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
        val data = StringBuilder("")
        val resources = arrayListOf<Resource>()
        content.split("\n").forEach { text ->
            var text1 = text
            for (image in AppPattern.images(text)) {
                val src = NetworkUtils.getAbsoluteURL(chapter.url, image.src)
                val originalHref =
                    "${MD5Utils.md5Encode16(src)}.${BookHelp.getImageSuffix(src)}"
                val href =
                    "Images/${MD5Utils.md5Encode16(src)}.${BookHelp.getImageSuffix(src)}"
                val vFile = BookHelp.getImage(book, src)
                val fp = FileResourceProvider(vFile.parent)
                if (vFile.exists()) {
                    val img = LazyResource(fp, href, originalHref)
                    resources.add(img)
                }
                text1 = text1.replace(src, "../${href}")
            }
            data.append(text1).append("\n")
        }
        return data.toString() to resources
    }

    private fun setEpubMetadata(epubBook: EpubBook) {
        val metadata = Metadata()
        metadata.titles.add(book.name)//书籍的名称
        metadata.authors.add(Author(book.getRealAuthor()))//书籍的作者
        metadata.language = "zh"//数据的语言
        metadata.dates.add(Date())//数据的创建日期
        metadata.publishers.add("FunRead")//数据的创建者
        metadata.descriptions.add(book.getDisplayIntro())//书籍的简介
        //metadata.subjects.add("")//书籍的主题，在静读天下里面有使用这个分类书籍
        epubBook.metadata = metadata
    }
}
