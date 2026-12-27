package com.farfarfun.funread

import com.farfarfun.funread.api.Artwork
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.api.BookEdit
import com.farfarfun.funread.api.DetailWrite
import com.farfarfun.funread.api.persistDetails
import com.farfarfun.funread.api.markRefreshFailed
import com.farfarfun.funread.api.replaceDetailChapters
import com.farfarfun.funread.api.findDetails
import com.farfarfun.funread.api.saveBookEdit
import com.farfarfun.funread.api.saveBookSourceEdit
import com.farfarfun.funread.api.importBookDraft
import com.farfarfun.funread.api.importRssDraft
import com.farfarfun.funread.api.importTtsDraft
import com.farfarfun.funread.api.saveRssSourceEdit
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.Cache
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.api.setShelfGroups
import com.farfarfun.funread.api.setShelfOrder
import com.farfarfun.funread.api.setShelfUpdates
import com.farfarfun.funread.api.reorderReplaceRules
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.api.saveRule
import com.farfarfun.funread.data.entities.TxtTocRule
import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import android.os.Bundle
import com.farfarfun.funread.model.NativeCore
import android.view.MotionEvent
import android.os.SystemClock
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import androidx.lifecycle.ViewModelProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.data.entities.RssStar
import com.farfarfun.funread.data.entities.RssReadRecord
import com.farfarfun.funread.ui.rss.article.ReadRecordDialog
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.ui.dict.rule.DictRuleActivity
import com.farfarfun.funread.ui.dict.rule.DictRuleEditDialog
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.localBook.TextFile
import com.farfarfun.funread.constant.BookType
import java.security.MessageDigest
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.info.edit.BookInfoEditActivity
import com.farfarfun.funread.ui.book.info.edit.BookInfoEditViewModel
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.SearchMenu
import com.farfarfun.funread.ui.book.read.ReadBookViewModel
import com.farfarfun.funread.ui.book.searchContent.SearchResult
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import java.util.concurrent.CompletableFuture
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.config.AutoReadDialog
import com.farfarfun.funread.ui.book.read.config.ReadAloudConfigDialog
import com.farfarfun.funread.ui.book.read.config.ReadAloudDialog
import com.farfarfun.funread.ui.book.read.config.PageKeyDialog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.ui.book.read.config.MoreConfigDialog
import com.farfarfun.funread.ui.book.read.config.ReadStyleDialog
import com.farfarfun.funread.ui.book.read.config.BgTextConfigDialog
import com.farfarfun.funread.ui.book.read.config.PaddingConfigDialog
import com.farfarfun.funread.ui.book.read.config.TipConfigDialog
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.ui.book.toc.TocActivity
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.ui.about.ReadRecordActivity
import com.farfarfun.funread.ui.book.bookmark.AllBookmarkActivity
import com.farfarfun.funread.ui.rss.favorites.RssFavoritesActivity
import com.farfarfun.funread.ui.rss.subscription.RuleSubActivity
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import com.farfarfun.funread.api.saveTocPosition
import com.farfarfun.funread.api.saveShelfCover
import com.farfarfun.funread.api.saveShelfGroup
import com.farfarfun.funread.api.saveShelfVariable
import com.farfarfun.funread.api.setShelfUpdateEnabled
import com.farfarfun.funread.api.removeShelfBooks
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class UpgradeParityTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val phase = InstrumentationRegistry.getArguments().getString("phase")
    private val directory = File(instrumentation.targetContext.filesDir, "comparison")
    private val started = SystemClock.elapsedRealtime()

    private fun capture(screen: Class<out Activity>, name: String, vararg text: String, url: String? = null) {
        val intent = Intent(instrumentation.targetContext, screen)
        if (url != null) intent.putExtra("bookUrl", url)
        ActivityScenario.launch<Activity>(intent).use {
            expectVisible(*text)
            screenshot(name)
        }
    }

    private fun screenshot(name: String) {
        // The stock RotateLoading redraws continuously until the pending request times out.
        if (name != "shelfLink" && name != "rssShelfLink") instrumentation.waitForIdleSync()
        SystemClock.sleep(500)
        var bitmap = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
        val scanRow = when (name) {
            "auto", "playback", "audio" -> 548
            "edit", "edited" -> 106
            "backupSettings", "rssEdit", "sourceEdit" -> 52
            "bookGroups" -> 98
            "tocPicker" -> 130 // Picker toolbar, between the first rule and its example underneath.
            "speechEngines" -> 202
            else -> null
        }
        if (scanRow != null) {
            // Semantics may be ready before the texture reaches the compositor.
            val deadline = SystemClock.elapsedRealtime() + 5000
            while (SystemClock.elapsedRealtime() < deadline) {
                val y = bitmap.height * scanRow / 640
                val ready = if (name == "tocPicker" || name == "bookGroups" || scanRow == 52) {
                    // Wait for the title to reach the compositor.
                    val left = bitmap.width * 48 / 320
                    val right = bitmap.width * 186 / 320
                    val background = bitmap.getPixel(bitmap.width * 42 / 320, y)
                    if (name != "tocPicker") {
                        // Shelf rows can also have text here, but only the dialog has light text on a dark bar.
                        android.graphics.Color.red(background) < 128 && (left until right).any {
                            android.graphics.Color.red(bitmap.getPixel(it, y)) > 200
                        }
                    } else (left until right).any { bitmap.getPixel(it, y) != background }
                } else if (name == "speechEngines") {
                    // The dimmed activity borders are visible even before the first engine row.
                    listOf(242, 278).all { center ->
                        val left = (center - 12) * bitmap.width / 320
                        val right = (center + 12) * bitmap.width / 320
                        val background = bitmap.getPixel(left, y)
                        (left until right).any { bitmap.getPixel(it, y) != background }
                    }
                } else {
                    val background = bitmap.getPixel(0, y)
                    (0 until bitmap.width).any { bitmap.getPixel(it, y) != background }
                }
                if (ready) break
                bitmap.recycle()
                SystemClock.sleep(100)
                bitmap = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
            }
        }
        directory.resolve("$phase-$name.png").outputStream().use { stream ->
            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream))
        }
        bitmap.recycle()
        val seconds = (SystemClock.elapsedRealtime() - started) / 1000
        instrumentation.sendStatus(2, Bundle().apply {
            putString(android.app.Instrumentation.REPORT_KEY_STREAMRESULT, "\n$phase ${seconds}s $name\n")
        })
        if (name in listOf("dictionary", "tocRules", "bookmarkEditor", "speechEngines")) {
            SystemClock.sleep(1000)
            screenshot("${name}Later")
        }
    }

    private fun dialogs() = listOf(
        runCatching { aboutFixture(::screenshot) },
        runCatching { richTextFixture(::screenshot) },
        runCatching { logDialogsFixture(::screenshot) },
        runCatching {
            photoFixture { name, bounds ->
                directory.resolve("$phase-$name.txt").writeText(bounds)
                screenshot(name)
            }
        },
        runCatching { waitDialogFixture(::screenshot) },
        runCatching { speechEngineFixture(::screenshot) },
        runCatching { directory.resolve("$phase-components.txt").writeText(offlineComponents(phase == "upgrade")) }
    )

    @Test
    fun checkUpgrade() {
        assumeTrue(phase in listOf("original", "repeat", "warm", "upgrade"))
        val readerUrl = "https://offline.invalid/reader"
        val suite = InstrumentationRegistry.getArguments().getString("suite")
        if (phase == "original") check(directory.mkdir())
        fun report(name: String, content: () -> String) = runCatching {
            directory.resolve("$phase-$name.txt").writeText(content())
        }
        val results = when (suite) {
            "reader" -> listOf(
                runCatching { duplicateTitleCases() },
                runCatching { offlineReading(readerUrl) },
                report("web") { offlineWeb(readerUrl, phase == "original") },
                report("sockets") { offlineSockets(reference = phase != "upgrade") },
                report("webdav") { offlineWebDav() },
                report("provider") { offlineProvider(readerUrl) }
            )
            "sources" -> listOf(
                runCatching { if (phase != "original") verifyRetainedCache() },
                runCatching { if (phase == "upgrade") checkDetailWrites() },
                runCatching { if (phase == "upgrade") checkBookEdits() },
                runCatching { if (phase == "upgrade") checkAnimatedCover() },
                runCatching { if (phase == "upgrade") checkSourceEdits() },
                runCatching { if (phase == "upgrade") checkRuleWrites() },
                runCatching { sourceListFixture(::screenshot) },
                runCatching { rssListFixture(::screenshot) },
                runCatching { sourceEditorsFixture(::screenshot, ::changeField) },
                runCatching { webLoginFixture(::screenshot) },
                runCatching { sourceLoginFixture(phase != "upgrade", ::screenshot) },
                runCatching { checkSourceFixture(::screenshot) },
                report("source") { offlineSource() }
            )
            "imports" -> listOf(runCatching { importFixture(::screenshot) })
            "links" -> listOf(
                runCatching { filePickerFixture(::screenshot) },
                report("shared") { sharedTextFixture() },
                runCatching { openUrlFixture(::screenshot) }
            )
            "dialogs" -> dialogs() + listOf(
                runCatching { verificationFixture(::screenshot, ::changeField) },
                runCatching { browserFixture(::screenshot) },
                runCatching { toastFixture() },
                runCatching { searchScopeFixture(::screenshot) },
                runCatching { bookmarkEditorFixture(::screenshot, ::changeField) },
                runCatching { mangaSettingsFixture(::screenshot) },
                runCatching { audioFixture(::screenshot) }
            )
            "settings" -> listOf(
                runCatching { launchFixture(::screenshot) },
                runCatching { permissionFixture(::screenshot) },
                runCatching { associationFixture(::screenshot) },
                runCatching { replaceListFixture(::screenshot) },
                runCatching { replaceEditorFixture(::screenshot, ::changeField) },
                runCatching { ttsEditorFixture(::screenshot, ::changeField) },
                runCatching { serverEditorFixture(::screenshot, ::changeField, original = phase != "upgrade") },
                runCatching { themesFixture(::screenshot) },
                runCatching { coverConfigFixture(::screenshot) },
                runCatching { welcomeFixture(::screenshot) },
                runCatching { maintenanceFixture(::screenshot) },
                runCatching { uploadRuleFixture(::screenshot) },
                runCatching { restoreIgnoreFixture(::screenshot) },
                runCatching { serversFixture(::screenshot) },
                runCatching { bookFilesFixture(false, ::screenshot) },
                runCatching { bookFilesFixture(true, ::screenshot) },
                runCatching { fileManagerFixture(::screenshot) }
            )
            "library" -> library() + listOf(
                runCatching { dictionaryFixture { screenshot("lookup") } },
                runCatching { tocRulesFixture(::screenshot, ::changeField) },
                runCatching { shelfManageFixture(::screenshot) },
                runCatching { renameOfflineBook() },
                report("encoding") { offlineScript() },
                report("scriptHttp") { offlineScriptHttp() },
                report("archives") { offlineArchives() },
                report("manga") { mangaPositions() },
                report("local") { localText() }
            ) + upgradeChecks()
            else -> error("Unknown device suite $suite")
        }
        checkFixtures(results)
    }

    private fun upgradeChecks(): List<Result<*>> =
        if (phase == "upgrade") listOf(
            runCatching { checkSourceTransaction() },
            runCatching { checkBackupFailures() },
            runCatching { checkVerificationSessions() },
            runCatching { checkReaderProgressWrites() },
            runCatching { checkBookVariables() },
            runCatching { checkZipResponse() },
            runCatching { checkLocalDirectories() },
            runCatching { checkFolderImport() },
            runCatching { checkRuleImports() },
            runCatching { checkSourceAccess() },
            runCatching { checkSpeechEngines() },
            runCatching { checkPlaybackControls() },
            runCatching { checkShelfGroups() },
            runCatching { checkExplorePages() },
            runCatching { SourceManagementTest().validationPreservesConcurrentChanges() },
            runCatching { SourceManagementTest().editDoesNotRestoreDeletedRulesOrRevertOtherManagementChanges() },
            runCatching { SourceManagementTest().dragUpdatesSearchOrderAndStaleSelectionsAreAtomic() },
            runCatching { SourceManagementTest().suspendedRssSelectionUsesCurrentGroupsAndRejectsChangedRules() },
            runCatching { checkContentSearch() },
            runCatching { checkBookSearch() },
            runCatching { checkRssArticles() }
        ) else emptyList()

    private fun library(): List<Result<*>> {
        val stamp = 1700000000000L
        val records = arrayOf(
            ReadRecord("A", "雪国", 60000, stamp),
            ReadRecord("B", "雪国", 1000, stamp)
        )
        val bookmark = Bookmark(
            time = stamp, bookName = "雪国", bookAuthor = "Author",
            chapterIndex = 3, chapterPos = 17, chapterName = "Chapter 4",
            bookText = "正文 😀", content = "笔记"
        )
        val star = RssStar(
            origin = "https://example.invalid", link = "local", starTime = stamp,
            title = "Offline feed", group = "News", pubDate = "2023-11-14"
        )
        val pref = "readRecordSort"
        val history = listOf(
            RssReadRecord("https://example.invalid/first", "Recent 雪😀", stamp),
            RssReadRecord("https://example.invalid/older", "Older article", stamp - 1),
            RssReadRecord("offline", null, null)
        )
        val stored = runCatching {
            if (phase == "original") {
                appDb.readRecordDao.insert(*records)
                appDb.bookmarkDao.insert(bookmark)
                appDb.rssStarDao.insert(star)
                appDb.rssReadRecordDao.insertRecord(*history.reversed().toTypedArray())
                appDb.dictRuleDao.insert(
                    DictRule("词典 雪😀", sortNumber = -100),
                    DictRule("Disabled dictionary", "https://dict.invalid/{{key}}", "@CSS:span@text",
                        enabled = false, sortNumber = -99)
                )
                appDb.ruleSubDao.insert(*(0..2).map {
                    RuleSub(id = stamp + it, name = "Fixture $it 雪", url = "https://offline.invalid/rule/$it",
                        type = it, customOrder = it - 100)
                }.toTypedArray())
                check(LocalConfig.edit().putInt(pref, 2).commit())
            }
            assertEquals(2, LocalConfig.getInt(pref, -1))
            for (record in records) {
                assertEquals(record.readTime, appDb.readRecordDao.getReadTime(record.deviceId, record.bookName))
            }
            assertEquals(bookmark, appDb.bookmarkDao.all.single { it.time == stamp })
            assertEquals(star, appDb.rssStarDao.get(star.origin, star.link))
            assertEquals(history, appDb.rssReadRecordDao.getRecords())
            appDb.readRecordDao.deleteByName("Offline Reader")
        }
        val reading = runCatching { capture(ReadRecordActivity::class.java, "records", "雪国", "1分钟1秒") }
        val marks = runCatching { capture(AllBookmarkActivity::class.java, "bookmarks", "Chapter 4", "正文", "笔记") }
        val favorites = runCatching {
            ActivityScenario.launch(RssFavoritesActivity::class.java).use { scenario ->
                expectVisible("Offline feed")
                screenshot("favorites")
                val dialog = ReadRecordDialog()
                scenario.onActivity { dialog.show(it.supportFragmentManager, "history") }
                expectVisible("Recent 雪😀", "Older article", "offline")
                screenshot("rssHistory")
                scenario.onActivity { dialog.dismissNow() }
            }
        }
        val subscriptions = runCatching {
            capture(RuleSubActivity::class.java, "subscriptions", "Fixture 0", "Fixture 1", "Fixture 2")
        }
        val export = runCatching {
            cacheBooksFixture { panel ->
                screenshot(panel)
                if (panel == "cache") directory.resolve("$phase-export.txt").writeText(offlineExport())
            }
        }
        val dictionary = runCatching {
            ActivityScenario.launch(DictRuleActivity::class.java).use { scenario ->
                expectVisible("词典 雪😀", "Disabled dictionary")
                screenshot("dictionary")
                val editor = DictRuleEditDialog("Disabled dictionary")
                scenario.onActivity { editor.show(it.supportFragmentManager, "dictionaryEditor") }
                expectVisible("Disabled dictionary", "dict.invalid", "@CSS:span@text")
                screenshot("dictEdit")
                renameDictionary(editor)
            }
        }
        return listOf(stored, reading, marks, favorites, subscriptions, export, dictionary)
    }

    private fun checkSourceEdits() = kotlinx.coroutines.runBlocking {
        val draft = importBookDraft("https://draft.invalid") {
            """[{"bookSourceName":"第一本😀"},{"bookSourceName":"第二本"}]"""
        }
        assertEquals("第一本😀", draft.bookSourceName)
        assertEquals("CI RSS", importRssDraft("""{"sourceName":"CI RSS"}""").sourceName)
        assertEquals("CI TTS", importTtsDraft("""[{"name":"CI TTS","url":"ci://tts"}]""").name)
        check(runCatching { importBookDraft("[]") }.isFailure)
        check(runCatching { importRssDraft("[{}]") }.isFailure)
        val books = appDb.bookSourceDao
        val feeds = appDb.rssSourceDao
        val stars = appDb.rssStarDao
        val cache = appDb.cacheDao
        val key = "ci://edit/%_"
        val other = key + "2"
        val old = BookSource(bookSourceUrl = key, bookSourceName = "CI edit")
        val feed = RssSource(sourceUrl = "ci://feed/old", sourceName = "CI feed")
        val renamed = feed.copy(sourceUrl = "ci://feed/new", ruleImage = "@src")
        val star = RssStar(origin = feed.sourceUrl, link = "ci://star", title = "CI old")
        val conflict = star.copy(origin = renamed.sourceUrl, title = "CI new")
        val own = Cache("v_${key}_a", "old")
        val keep = Cache("v_ci://edit/other_a", "keep")
        check(books.getBookSource(key) == null && books.getBookSource(other) == null)
        check(feeds.getByKey(feed.sourceUrl) == null && feeds.getByKey(renamed.sourceUrl) == null)
        check(cache.get(own.key) == null && cache.get(keep.key) == null)
        check(stars.get(star.origin, star.link) == null && stars.get(conflict.origin, conflict.link) == null)
        try {
            books.insert(old, old.copy(bookSourceUrl = other))
            cache.insert(own, keep)
            SourceConfig.setBookScore(other, "CI", "Test", 2)
            val moved = old.copy(bookSourceUrl = other)
            check(runCatching { saveBookSourceEdit(old, moved) }.isFailure)
            check(cache.get(own.key) != null && books.getBookSource(key) != null)
            books.delete(other)
            saveBookSourceEdit(old, moved)
            check(books.getBookSource(key) == null && cache.get(own.key) == null)
            check(cache.get(keep.key)?.value == "keep" && SourceConfig.getBookScore(other, "CI", "Test") == 2)
            check(runCatching { saveBookSourceEdit(old, old.copy()) }.isFailure)
            feeds.insert(feed)
            stars.insert(star, conflict)
            check(runCatching { saveRssSourceEdit(feed, renamed) }.isFailure)
            check(feeds.getByKey(feed.sourceUrl) != null && feeds.getByKey(renamed.sourceUrl) == null)
            check(stars.get(star.origin, star.link)?.title == star.title)
            stars.delete(conflict.origin, conflict.link)
            saveRssSourceEdit(feed, renamed)
            check(stars.get(conflict.origin, conflict.link)?.title == star.title)
            check(feeds.getByKey(renamed.sourceUrl)?.ruleImage == "@src")
            check(runCatching { saveRssSourceEdit(renamed.copy(ruleImage = "old"), renamed.copy()) }.isFailure)
        } finally {
            books.delete(key)
            books.delete(other)
            feeds.delete(feed.sourceUrl)
            feeds.delete(renamed.sourceUrl)
            stars.delete(star.origin, star.link)
            stars.delete(conflict.origin, conflict.link)
            cache.delete(own.key)
            cache.delete(keep.key)
            SourceConfig.removeSource(other)
        }
    }

    private fun checkAnimatedCover() = kotlinx.coroutines.runBlocking {
        val context = instrumentation.targetContext
        val file = File.createTempFile("cover", ".gif", context.cacheDir)
        try {
            val frames = ("47494638396101000100800000000000ffffff" +
                "21f904000a0000002c0000000001000100000202440100" +
                "21f904000a0000002c00000000010001000002024c01003b")
                .chunked(2).map { it.toInt(16).toByte() }.toByteArray()
            file.writeBytes(frames)
            val encoded = android.util.Base64.encodeToString(frames, android.util.Base64.NO_WRAP)
            check(context.readerImage("", "data:image/gif;base64,$encoded", 80, 112).contentEquals(frames))
            val svg = """<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="#336699"/></svg>"""
            val fit = Artwork.bitmap(svg.encodeToByteArray(), 12, 12, fit = true)
            assertEquals(12 to 6, fit.width to fit.height)
            val crop = Artwork.bitmap(svg.encodeToByteArray(), 12, 12)
            assertEquals(12 to 12, crop.width to crop.height)
            assertEquals(0xff336699.toInt(), crop.getPixel(6, 6))
            file.writeText(svg)
            check(NativeCore.svgSize(null, file.absolutePath)!!.contentEquals(intArrayOf(40, 20)))
            val vector = checkNotNull(NativeCore.svgBitmap(null, file.absolutePath, 12, 12))
            assertEquals(13 to 6, vector.width to vector.height)
            assertEquals(0xff336699.toInt(), vector.getPixel(6, 3))
            val label = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 36"><text x="2" y="28" font-size="22">Aa中文</text></svg>"""
            val glyphs = Artwork.bitmap(label.encodeToByteArray())
            assertEquals(100 to 36, glyphs.width to glyphs.height)
            assertEquals(0, glyphs.getPixel(99, 0))
            for (range in listOf(2..22, 36..66)) {
                check(range.any { x -> (5..28).any { y -> glyphs.getPixel(x, y) ushr 24 != 0 } })
            }
            file.writeBytes(frames)
            val requests = java.util.concurrent.atomic.AtomicInteger()
            val server = object : fi.iki.elonen.NanoHTTPD("127.0.0.1", 0) {
                override fun serve(session: IHTTPSession): Response {
                    requests.incrementAndGet()
                    return newFixedLengthResponse(Response.Status.OK, "image/gif",
                        frames.inputStream(), frames.size.toLong())
                }
            }
            server.start()
            try {
                val url = "http://127.0.0.1:${server.listeningPort}/${file.name}"
                repeat(2) { check(Artwork.bytes(url).contentEquals(frames)) }
                assertEquals(1, requests.get())
                check(Artwork.bytes(url, cache = false).contentEquals(frames))
                assertEquals(2, requests.get())
                check(Artwork.bytes(url, manga = true).contentEquals(frames))
                assertEquals(3, requests.get())
            } finally {
                server.stop()
            }
            check(context.readerImage("", file.absolutePath, 80, 112).contentEquals(frames))
        } finally {
            file.delete()
        }
    }

    private fun checkBookEdits() {
        val dao = appDb.bookDao
        val book = Book(bookUrl = "ci://edit-a", name = "CIOriginal", author = "测试", type = BookType.text)
        val other = book.copy(bookUrl = "ci://edit-b", name = "CIConflict")
        val from = File(BookHelp.cachePath, book.getFolderName())
        val conflict = File(BookHelp.cachePath, book.copy(name = other.name).getFolderName())
        val target = File(BookHelp.cachePath, book.copy(name = "CIRenamed").getFolderName())
        for (row in listOf(book, other)) {
            check(dao.getBook(row.bookUrl) == null && dao.getBook(row.name, row.author) == null)
        }
        check(!from.exists() && !target.exists() && !conflict.exists())
        try {
            val started = System.currentTimeMillis()
            check(from.mkdirs())
            from.resolve("chapter").writeText("原文")
            // A pending import may write its files before its Room row becomes visible.
            kotlinx.coroutines.runBlocking { BookHelp.clearInvalidCache(started) }
            check(from.resolve("chapter").readText() == "原文")
            dao.insert(book.copy(durChapterPos = 23), other)
            check(conflict.mkdirs())
            val old = started - 60_000
            check(conflict.setLastModified(old) && from.setLastModified(old))
            kotlinx.coroutines.runBlocking { BookHelp.clearInvalidCache(started) }
            check(!conflict.exists() && from.resolve("chapter").readText() == "原文")
            val image = BookHelp.getImage(book, "https://ci.invalid/recent.png")
            check(image.parentFile!!.mkdirs())
            image.writeText("new")
            val stale = image.resolveSibling("stale.png")
            stale.writeText("old")
            check(stale.setLastModified(old))
            BookHelp.retainImages(book, emptySet(), 1L until started)
            check(image.readText() == "new" && !stale.exists())
            val edit = BookEdit(other.name, book.author, 0, "cover", "intro")
            check(runCatching { saveBookEdit(book, edit) }.isFailure)
            check(from.resolve("chapter").readText() == "原文" && !conflict.exists())
            check(dao.getBook(book.bookUrl)?.name == book.name)
            check(target.mkdirs())
            val rename = edit.copy(name = "CIRenamed")
            check(runCatching { saveBookEdit(book, rename) }.isFailure)
            check(dao.getBook(book.bookUrl)?.name == book.name && target.delete())
            val saved = saveBookEdit(book, rename)
            check(saved.durChapterPos == 23 && saved.name == rename.name)
            check(target.resolve("chapter").readText() == "原文" && !from.exists())
            check(runCatching { saveBookEdit(book, edit.copy(name = "stale")) }.isFailure)
            check(dao.getBook(book.bookUrl)?.name == saved.name)
        } finally {
            dao.delete(book, other)
            from.deleteRecursively()
            target.deleteRecursively()
            conflict.deleteRecursively()
        }
    }

    private fun checkDetailWrites() {
        val book = Book(bookUrl = "ci://details", name = "CI Temporary", author = "雪", type = BookType.text)
        val other = book.copy(bookUrl = "ci://occupied", name = "CI Other")
        val dao = appDb.bookDao
        for (row in listOf(book, other)) {
            check(!dao.has(row.bookUrl) && !dao.has(row.name, row.author))
        }
        val chapter = BookChapter(bookUrl = book.bookUrl, url = "one", title = "第一章")
        try {
            val preview = persistDetails(book, listOf(chapter), DetailWrite.Preview)
            check(preview.type == (BookType.text or BookType.notShelf))
            check(!findDetails(book.name, book.author, other.bookUrl).shelved)
            dao.upProgress(book.bookUrl, 42)
            val saved = persistDetails(preview, listOf(chapter), DetailWrite.Add)
            check(saved.durChapterPos == 42 && saved.type == BookType.text)
            check(findDetails("", "", book.bookUrl).shelved)
            dao.insert(other)
            check(runCatching { persistDetails(preview, null, DetailWrite.Preview) }.isFailure)
            check(runCatching { persistDetails(other.copy(name = "CI Stale"), null, DetailWrite.Add) }.isFailure)
            check(dao.getBook(other.bookUrl)?.name == other.name)
            check(runCatching { replaceDetailChapters(saved, other, emptyList()) }.isFailure)
            check(runCatching { replaceDetailChapters(saved, saved, listOf(chapter.copy(bookUrl = other.bookUrl))) }.isFailure)
            check(appDb.bookChapterDao.getChapterList(book.bookUrl).single().title == chapter.title)
            check(dao.getBook(book.bookUrl)?.type == BookType.text)
            dao.update(saved.copy(durChapterPos = 73, group = 4L, order = 17, customCoverUrl = "new"))
            markRefreshFailed(saved)
            val failed = checkNotNull(dao.getBook(book.bookUrl))
            check(failed.type == (BookType.text or BookType.updateError) && failed.durChapterPos == 73)
            val refreshed = saved.copy(lastCheckTime = saved.lastCheckTime + 1)
            replaceDetailChapters(saved, refreshed, listOf(chapter), background = true)
            markRefreshFailed(saved)
            val latest = checkNotNull(dao.getBook(book.bookUrl))
            check(latest.durChapterPos == 73 && latest.group == 4L && latest.order == 17)
            check(latest.customCoverUrl == "new" && latest.type == BookType.text)
            check(runCatching { replaceDetailChapters(saved, saved, emptyList(), background = true) }.isFailure)
            check(appDb.bookChapterDao.getChapterList(book.bookUrl).single().title == chapter.title)
        } finally {
            dao.delete(book, other)
        }
    }

    private fun checkRuleWrites() {
        val replacements = appDb.replaceRuleDao
        val replacement = ReplaceRule(id = -9007199254741001L, name = "CI stale rule")
        check(replacements.findById(replacement.id) == null)
        try {
            replacements.insert(replacement.copy(pattern = "new"))
            reorderReplaceRules(mapOf(replacement to 32))
            val stored = checkNotNull(replacements.findById(replacement.id))
            check(stored.order == 32 && stored.pattern == "new")
        } finally {
            replacements.delete(replacement)
        }

        val dict = appDb.dictRuleDao
        fun saveDictionaryRule(original: String?, row: DictRule) = saveRule(original, false,
            mapOf("name" to row.name, "urlRule" to row.urlRule, "showRule" to row.showRule))
        fun saveTocRule(original: Long, row: TxtTocRule) = saveRule(original.toString(), true,
            mapOf("name" to row.name, "id" to row.id, "rule" to row.rule))
        val row = DictRule(name = "CI stale dictionary")
        check(dict.getByName(row.name) == null)
        try {
            dict.insert(row.copy(urlRule = "edited"))
            appDb.changeRules("dictRules", mapOf("action" to "enable", "ids" to listOf(row.name), "enabled" to false))
            appDb.changeRules("dictRules", mapOf("action" to "move", "orders" to mapOf(row.name to 12)))
            val current = checkNotNull(dict.getByName(row.name))
            check(!current.enabled && current.sortNumber == 12 && current.urlRule == "edited")
            val other = DictRule(name = "CI occupied dictionary")
            check(dict.getByName(other.name) == null)
            try {
                saveDictionaryRule(null, other)
                check(runCatching { saveDictionaryRule(row.name, other) }.isFailure)
                check(dict.getByName(other.name)?.urlRule == "")
                check(dict.getByName(row.name)?.urlRule == "edited")
                saveDictionaryRule(row.name, row.copy(showRule = "new"))
                val changed = checkNotNull(dict.getByName(row.name))
                check(changed.showRule == "new" && !changed.enabled && changed.sortNumber == 12)
            } finally {
                dict.delete(other)
            }
            dict.delete(current)
            appDb.changeRules("dictRules", mapOf("action" to "enable", "ids" to listOf(row.name), "enabled" to true))
            check(dict.getByName(row.name) == null)
        } finally {
            dict.delete(row)
        }

        val dao = appDb.txtTocRuleDao
        val stale = TxtTocRule(id = Long.MIN_VALUE, name = "old")
        check(dao.get(stale.id) == null)
        try {
            dao.insert(stale.copy(name = "edited"))
            appDb.changeRules("txtTocRules", mapOf("action" to "enable", "ids" to listOf(stale.id.toString()), "enabled" to false))
            appDb.changeRules("txtTocRules", mapOf("action" to "move", "orders" to mapOf(stale.id.toString() to 42)))
            val saved = checkNotNull(dao.get(stale.id))
            check(saved.name == "edited" && !saved.enable && saved.serialNumber == 42)
            check(runCatching { saveTocRule(stale.id, stale.copy(rule = "[")) }.isFailure)
            check(dao.get(stale.id)?.name == "edited")
            saveTocRule(stale.id, stale.copy(rule = "^Chapter"))
            check(dao.get(stale.id)?.serialNumber == 42 && dao.get(stale.id)?.enable == false)
            dao.delete(saved)
            check(runCatching { saveTocRule(stale.id, stale) }.isFailure)
            appDb.changeRules("txtTocRules", mapOf("action" to "enable", "ids" to listOf(stale.id.toString()), "enabled" to true))
            check(dao.get(stale.id) == null)
        } finally {
            dao.delete(stale)
        }
    }

    private fun checkSourceSelection() {
        val dao = appDb.bookSourceDao
        val rows = (1..3).map { index ->
            com.farfarfun.funread.data.entities.BookSource(
                bookSourceUrl = "ci://export/$index", bookSourceName = "CI export $index",
                bookSourceGroup = "CI:雪", customOrder = index)
        }
        check(rows.all { dao.getBookSource(it.bookSourceUrl) == null })
        dao.insert(*rows.toTypedArray())
        try {
            val selected = rows.take(2).map { checkNotNull(dao.getBookSourcePart(it.bookSourceUrl)) }
            fun export(total: Int) = com.farfarfun.funread.api.selectedSources(
                selected, total, "group:CI:雪", 0, false, com.farfarfun.funread.api.BookSourceSort.Default
            ).map { it.bookSourceUrl }
            val urls = selected.map { it.bookSourceUrl }
            assertEquals(urls.reversed(), export(2))
            assertEquals(urls.reversed(), export(4))
            assertEquals(urls, export(10))
        } finally {
            dao.delete(*rows.toTypedArray())
        }
    }

    private fun checkArchiveSelection() = kotlinx.coroutines.runBlocking {
        val saved = AppConfig.defaultBookTreeUri
        val folder = directory.resolve("archive-selection")
        check(folder.mkdir())
        val archive = folder.resolve("entries.zip")
        val entry = "CIExactEntry.txt"
        val dao = appDb.bookDao
        check(dao.getBookByFileName(entry) == null && !dao.has("CIExactEntry", ""))
        try {
            java.util.zip.ZipOutputStream(archive.outputStream()).use { stream ->
                for (name in listOf(entry, "other/$entry", "skip.bin", "目录/雪😀.txt")) {
                    stream.putNextEntry(java.util.zip.ZipEntry(name))
                    stream.write(name.toByteArray())
                    stream.closeEntry()
                }
            }
            AppConfig.defaultBookTreeUri = android.net.Uri.fromFile(folder).toString()
            val uri = android.net.Uri.fromFile(archive)
            assertEquals(listOf(entry, "other/$entry", "目录/雪😀.txt"), com.farfarfun.funread.api.archiveBooks(uri))
            val source = com.farfarfun.funread.utils.FileDoc.fromFile(archive)
            val scratch = folder.resolve("scratch").also { check(it.mkdir()) }
            fun extract() = com.farfarfun.funread.utils.ArchiveUtils.deCompress(source, scratch) {
                it == "目录/雪😀.txt"
            }.single()
            val member = extract()
            assertEquals("目录/雪😀.txt", member.readText())
            member.appendText("stale tail")
            assertEquals("目录/雪😀.txt", extract().readText())
            var checks = 0
            val cancelled = runCatching {
                com.farfarfun.funread.utils.ArchiveUtils.deCompress(source, scratch, {
                    if (++checks == 4) throw java.util.concurrent.CancellationException()
                }) { true }
            }.exceptionOrNull()
            check(cancelled is java.util.concurrent.CancellationException)
            assertEquals("目录/雪😀.txt", member.readText())
            check(!member.parentFile!!.parentFile!!.resolve(entry).exists())
            for (asset in listOf("escape.zip", "links.zip", "crc.zip")) {
                val bad = folder.resolve(asset)
                instrumentation.context.assets.open(asset).use { bad.writeBytes(it.readBytes()) }
                val invalid = com.farfarfun.funread.utils.FileDoc.fromFile(bad)
                val problem = runCatching {
                    com.farfarfun.funread.utils.ArchiveUtils.deCompress(invalid, scratch) { true }
                }.exceptionOrNull()
                check(if (asset == "crc.zip") problem is java.io.IOException else problem is SecurityException) {
                    "$asset unexpected extraction result $problem"
                }
                check(scratch.listFiles()!!.single() == member.parentFile!!.parentFile)
            }
            val imported = com.farfarfun.funread.api.importArchiveEntry(uri, entry)
            assertEquals(entry, folder.resolve(entry).readText())
            check(imported.originName == entry)
            val good = com.farfarfun.funread.utils.FileDoc.fromFile(folder.resolve(entry))
            assertEquals(imported.bookUrl, com.farfarfun.funread.api.shelfFile(entry, good)?.bookUrl)
            check(runCatching { com.farfarfun.funread.api.shelfFile("other.txt", good) }.isFailure)
            val empty = folder.resolve("CIEmpty.txt").apply { check(createNewFile()) }
            val bad = com.farfarfun.funread.utils.FileDoc.fromFile(empty)
            val dir = com.farfarfun.funread.utils.FileDoc.fromFile(folder)
            assertEquals(setOf(good.uri), com.farfarfun.funread.api.importLocalFiles(listOf(bad, good, dir)))
            assertEquals(setOf(bad.uri), com.farfarfun.funread.api.deleteLocalFiles(listOf(dir, bad)))
            check(!empty.exists() && folder.isDirectory && archive.isFile)
        } finally {
            AppConfig.defaultBookTreeUri = saved
            dao.getBookByFileName(entry)?.let { dao.delete(it) }
            folder.deleteRecursively()
        }
    }

    private fun checkSourceTransaction() {
        checkArchiveSelection()
        checkSourceSelection()
        val export = Book(bookUrl = "ci://private", name = "雪😀", author = "CI",
            intro = "old", customIntro = "new", origin = "ci://source")
        val output = com.farfarfun.funread.api.exportShelf(directory, listOf(export))
        try {
            val row = org.json.JSONArray(output.readText()).getJSONObject(0)
            assertEquals(3, row.length())
            assertEquals(export.name, row.getString("name"))
            assertEquals(export.author, row.getString("author"))
            assertEquals(export.customIntro, row.getString("intro"))
        } finally {
            output.delete()
        }
        val old = Book(bookUrl = "ci://source/old", name = "CI switch", durChapterPos = 12345,
            durChapterTitle = "Chapter A", totalChapterNum = 1)
        val target = old.copy(bookUrl = "ci://source/new", durChapterPos = 0)
        val chapter = BookChapter(bookUrl = old.bookUrl, url = "a", title = "Chapter A")
        val next = chapter.copy(bookUrl = target.bookUrl)
        val books = appDb.bookDao
        val chapters = appDb.bookChapterDao
        check(!books.has(old.bookUrl) && !books.has(target.bookUrl) && !books.has(old.name, old.author))
        try {
            books.insert(old)
            chapters.insert(chapter)
            val urls = listOf(old.bookUrl)
            setShelfGroups(urls, 3L, append = false)
            setShelfGroups(urls, 5L, append = true)
            setShelfUpdates(urls, false)
            setShelfOrder(mapOf(old.bookUrl to 12))
            val edited = checkNotNull(books.getBook(old.bookUrl))
            check(edited.group == 7L && edited.order == 12 && !edited.canUpdate)
            check(edited.durChapterPos == 12345)
            // Duplicate index forces Room REPLACE to drop a row. Roll back the entire switch.
            check(runCatching { old.switchSourceTo(target, listOf(next, next.copy(url = "b"))) }.isFailure)
            assertEquals(12345, books.getBook(old.bookUrl)?.durChapterPos)
            assertEquals("a", chapters.getChapter(old.bookUrl, 0)?.url)
            check(books.getBook(target.bookUrl) == null)
            val other = old.copy(bookUrl = "ci://source/other", name = "CI other")
            check(!books.has(other.bookUrl) && !books.has(other.name, other.author))
            books.insert(other)
            try {
                check(runCatching { old.switchSourceTo(target.copy(name = other.name), listOf(next)) }.isFailure)
                check(runCatching { old.switchSourceTo(target.copy(bookUrl = other.bookUrl),
                    listOf(next.copy(bookUrl = other.bookUrl))) }.isFailure)
                check(books.has(other.bookUrl) && books.has(old.bookUrl))
            } finally {
                books.delete(other)
            }
            books.delete(old)
            check(runCatching { old.switchSourceTo(target, listOf(next), requireStored = true) }.isFailure)
            check(!books.has(target.bookUrl))
            check(!books.has("CI renamed", edited.author))
            books.insert(edited.copy(name = "CI renamed"))
            check(runCatching { old.switchSourceTo(target, listOf(next), requireStored = true) }.isFailure)
            check(books.getBook(old.bookUrl)?.name == "CI renamed" && !books.has(target.bookUrl))
            books.update(edited)
            val source = com.farfarfun.funread.data.entities.BookSource(
                bookSourceUrl = "ci://batch/target", bookSourceName = "CI batch", enabled = false)
            val sources = appDb.bookSourceDao
            check(sources.getBookSource(source.bookSourceUrl) == null)
            fun switchBatch() = old.switchSourceTo(target.copy(origin = source.bookSourceUrl),
                listOf(next), requireStored = true, batchSource = source.bookSourceUrl)
            check(runCatching { switchBatch() }.isFailure)
            sources.insert(source)
            try {
                check(runCatching { switchBatch() }.isFailure)
                check(books.has(old.bookUrl) && !books.has(target.bookUrl))
                sources.enable(source.bookSourceUrl, true)
                switchBatch()
            } finally {
                sources.delete(source)
            }
            check(books.getBook(old.bookUrl) == null)
            val switched = checkNotNull(books.getBook(target.bookUrl))
            check(switched.group == 7L && switched.order == 12 && !switched.canUpdate)
            assertEquals(12345, switched.durChapterPos)
            check(!com.farfarfun.funread.api.insertShelfBook(old, atTop = true))
            check(!com.farfarfun.funread.api.insertShelfBook(target.copy(name = "CI duplicate URL")))
            check(!books.has(old.bookUrl))
            check(books.getBook(target.bookUrl)?.name == switched.name)
            assertEquals("a", chapters.getChapter(target.bookUrl, 0)?.url)
            val stale = switched.copy(group = 0L, order = 0, durChapterPos = 0)
            books.setBookVariables(switched.bookUrl, """{"extra":"keep"}""")
            stale.saveShelfCover("new")
            stale.saveShelfVariable("😀")
            stale.setShelfUpdateEnabled(true)
            stale.saveShelfGroup(9L)
            val updated = checkNotNull(books.getBook(target.bookUrl))
            check(updated.getVariable("extra") == "keep" && updated.getCustomVariable() == "😀")
            check(updated.order == 12 && updated.durChapterPos == 12345 && updated.group == 9L)
            check(updated.customCoverUrl == "new" && updated.canUpdate)
            switched.saveTocPosition(0, 77)
            removeShelfBooks(listOf(stale.copy(name = "stale")), false)
            check(books.getBook(target.bookUrl)?.durChapterPos == 77)
            removeShelfBooks(listOf(updated), false)
            stale.saveShelfCover("deleted")
            check(!books.has(target.bookUrl))
        } finally {
            books.delete(old, target)
        }
    }

    private fun checkFixtures(fixtures: List<Result<*>>) {
        val failures = fixtures.mapNotNull { it.exceptionOrNull() }
        failures.firstOrNull()?.let { first ->
            failures.drop(1).forEach(first::addSuppressed)
            throw first
        }
    }

    private fun renameDictionary(editor: DictRuleEditDialog) {
        val dao = appDb.dictRuleDao
        val original = checkNotNull(dao.getByName("Disabled dictionary"))
        val updated = "改名 dictionary 😀"
        check(dao.getByName(updated) == null)
        changeField(original.name, updated)
        val save = editor.getString(R.string.action_save)
        try {
            clickLabel(save)
            val deadline = SystemClock.elapsedRealtime() + 10000
            while (dao.getByName(updated) == null && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(50)
            }
            val saved = checkNotNull(dao.getByName(updated))
            assertEquals(null, dao.getByName(original.name))
            assertEquals(original.enabled, saved.enabled)
            assertEquals(original.sortNumber, saved.sortNumber)
            assertEquals(original.urlRule, saved.urlRule)
            assertEquals(original.showRule, saved.showRule)
        } finally {
            dao.delete(original.copy(name = updated))
            dao.insert(original)
        }
    }

    private fun duplicateTitleCases() {
        val book = Book(bookUrl = "https://offline.invalid/titles", name = "Offline Reader")
        val chapter = BookChapter(bookUrl = book.bookUrl, url = "${book.bookUrl}/1", title = "Offline text")
        val processor = com.farfarfun.funread.help.book.ContentProcessor.get(book)
        for (head in listOf("", "《Offline Reader》Offline text", "【Offlinetext", "  Offline\ttext",
            "Offline　text", "书中 Offline text", "😀Offline text")) {
            val processed = processor.getContent(
                book, chapter, "$head\n正文", includeTitle = false, useReplace = false,
                chineseConvert = false, reSegment = false
            )
            val match = Regex("^(\\s|\\p{P}|Offline Reader)*Offline\\s*text\\s*").find("$head\n正文")
            assertEquals(head, match != null, processed.sameTitleRemoved)
            if (match != null) assertEquals("正文", processed.textList.single().trim())
        }
    }

    private fun renameOfflineBook() {
        val url = "https://edit.invalid/test"
        val name = "Cache test"
        val renamed = "雪/原.野😀123456789"
        val chapter = BookChapter(bookUrl = url, url = "$url/1", title = "Chapter")
        val text = "保留缓存😀"
        if (phase == "original") {
            val initial = Book(bookUrl = url, name = name, author = "Fixture", origin = "https://edit.invalid",
                type = BookType.text, totalChapterNum = 1, intro = "Original intro")
            appDb.bookDao.insert(initial)
            appDb.bookChapterDao.insert(chapter)
            BookHelp.saveText(initial, chapter, text)
        }
        val saved = checkNotNull(appDb.bookDao.getBook(url))
        val updated = if (phase == "repeat" || phase == "upgrade") name else renamed
        assertEquals(if (updated == name) renamed else name, saved.name)
        assertEquals(text, BookHelp.getContent(saved, chapter))
        val context = instrumentation.targetContext
        val intent = Intent(context, BookInfoEditActivity::class.java).putExtra("bookUrl", url)
        ActivityScenario.launch<BookInfoEditActivity>(intent).use { scenario ->
            expectVisible(saved.name, saved.author, "Original intro")
            screenshot("edit")
            changeFieldAndWait(saved.name, updated)
            screenshot("edited")
            checkNotNull(field(updated)) { "Title field reverted after an input frame" }
            lateinit var model: BookInfoEditViewModel
            scenario.onActivity {
                model = ViewModelProvider(it)[BookInfoEditViewModel::class.java]
            }
            clickLabel(context.getString(R.string.action_save))
            val deadline = SystemClock.elapsedRealtime() + 10000
            while ((appDb.bookDao.getBook(url)?.name != updated || model.book?.name != updated) && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(50)
            }
            assertEquals("Title passed to Android save", updated, model.book?.name)
        }
        val edited = checkNotNull(appDb.bookDao.getBook(url))
        assertEquals(updated, edited.name)
        assertEquals(saved.type, edited.type)
        assertEquals(null, edited.customIntro)
        assertEquals(text, BookHelp.getContent(edited, chapter))
    }

    private fun localText(): String = buildString {
        val samples = listOf(
            "第一章\n\n　甲 😀\n乙𠮷", "第一章\r\n问：\"早安\"\r\n答：\"好\"",
            "“锅”、“碗”和“筷子”", "“我来了”\n“请进”\n“谢谢”她说",
            "“甲”\n“乙”\n他回答：“甲”", "“漏了闭引号的内容😀", "甲的“山海”和“山海”",
            "A &quot;B&quot; C", "说：\"甲\"，又道：\"乙\"", "　\n\t\n"
        )
        samples.forEachIndexed { i, input ->
            val output = com.farfarfun.funread.help.book.ContentHelp.reSegment(input, "第一章")
            appendLine("reflow-$i " + output.map { it.code })
        }
        val digest = MessageDigest.getInstance("SHA-256")
        for (stem in listOf("《雪😀》作者：雨", "山 by 风", "开头《书》后记", "山 by 河 by 海", "雪 作者：风")) {
            val file = directory.resolve("$stem.txt")
            check(!file.exists())
            file.writeText("测试本地导入")
            try {
                val book = LocalBook.importFile(android.net.Uri.fromFile(file))
                try {
                    appendLine(listOf(stem, book.name, book.author, book.originName))
                } finally {
                    appDb.bookDao.delete(book)
                }
            } finally {
                file.delete()
            }
        }
        for (encoding in listOf("UTF-8", "GB18030")) for (headings in listOf(false, true)) {
            val file = directory.resolve("local-$encoding-$headings.txt")
            val line = "雪乡原野𠮷😀abc123\r\n"
            val body = if (headings) {
                "第一章 起\r\n　\t" + line.repeat(200) + "第二章 终\n\u00a0　" + line.repeat(150)
            } else {
                line.repeat(26000)
            }
            if (phase == "original") {
                val prefix = if (encoding == "UTF-8") "\uFEFF" else ""
                file.writeBytes((prefix + body).toByteArray(charset(encoding)))
            }
            val book = Book(bookUrl = file.absolutePath, type = BookType.local or BookType.text,
                originName = file.name, charset = encoding, latestChapterTime = file.lastModified(),
                tocUrl = if (headings) "^第[一二]章 [起终]" else "")
            TextFile.clear()
            val chapters = LocalBook.getChapterList(book)
            if (headings) assertEquals(2, chapters.size) else check(chapters.size > 40)
            appendLine(listOf(encoding, book.charset, book.tocUrl, book.wordCount, chapters.size))
            for (chapter in chapters) {
                val text = checkNotNull(LocalBook.getContent(book, chapter))
                check("雪乡原野" in text)
                val hash = digest.digest(text.toByteArray()).joinToString("") { "%02x".format(it) }
                appendLine(listOf(chapter.index, chapter.title, chapter.url, chapter.start,
                    chapter.end, chapter.wordCount, chapter.isVolume, text.length, hash))
            }
        }
        TextFile.clear()
    }

    private class Column(val start: Float, val end: Float, val text: String?, val selected: () -> Boolean)

    private class LineSample(val top: Float, val bottom: Float, val metrics: String, val original: Any?)

    private fun lines(page: TextPage): List<LineSample> {
        if (phase != "upgrade") {
            val lines = page.javaClass.getMethod("getLines").invoke(page) as List<*>
            return lines.map { value ->
                val line = checkNotNull(value)
                fun get(name: String) = line.javaClass.getMethod("get$name").invoke(line)
                val top = get("LineTop") as Float
                val bottom = get("LineBottom") as Float
                val metrics = listOf(get("ParagraphNum"), get("ChapterPosition"), get("PagePosition"),
                    top, get("LineBase"), bottom, get("IndentWidth"), get("WordSpacing"),
                    get("ExtraLetterSpacing"), get("ExtraLetterSpacingOffsetX")).joinToString(" ")
                LineSample(top, bottom, metrics, line)
            }
        }
        val data = page.layout
        return List(page.lineCount) { row ->
            val at = 3 + 5 * row
            val start = page.offsets[row]
            fun number(i: Int) = Float.fromBits(data[i])
            fun width(i: Int) = if (data[start + 2] == 8) 0f else number(start + i)
            val top = number(at + 2)
            val bottom = number(at + 4)
            val metrics = listOf(data[at + 1], data[at], page.pagePosition(row), top,
                number(at + 3), bottom, width(4), width(6), width(7), width(8)).joinToString(" ")
            LineSample(top, bottom, metrics, null)
        }
    }

    private fun columns(page: TextPage, row: Int, line: LineSample): List<Column> {
        if (line.original == null) {
            val data = page.layout
            val base = page.offsets[row]
            val image = data[base + 2] == 8
            fun end(i: Int): Int {
                if (i < 0) return 0
                val value = data[base + 11 + 3 * i]
                return if (value < 0) value.inv() else value
            }
            return List(page.columnCount(row)) { i ->
                val word = when {
                    image || data[base + 11 + 3 * i] < 0 -> null
                    i < Float.fromBits(data[base + 5]).toInt() -> "　"
                    else -> page.text.substring(page.pagePosition(row) + end(i - 1), page.pagePosition(row) + end(i))
                }
                val left = if (image) base + 3 else base + 12 + 3 * i
                Column(Float.fromBits(data[left]), Float.fromBits(data[left + 1]), word) {
                    val bounds = page.selection
                    bounds != null && page.highlight and 1 != 0 &&
                        (bounds[0] > bounds[1] || bounds[0] == bounds[1] &&
                            (row > bounds[2] || row == bounds[2] && i >= bounds[3])) &&
                        (bounds[0] < bounds[4] || bounds[0] == bounds[4] &&
                            (row < bounds[5] || row == bounds[5] && i <= bounds[6]))
                }
            }
        }
        // Only the original APK has the per-glyph Android objects.
        val list = line.original.javaClass.getMethod("getColumns").invoke(line.original) as List<*>
        return list.map { item ->
            val column = checkNotNull(item)
            val type = column.javaClass
            val text = type.methods.firstOrNull { it.name == "getCharData" }?.invoke(column) as String?
            Column(type.getMethod("getStart").invoke(column) as Float,
                type.getMethod("getEnd").invoke(column) as Float, text) {
                type.getMethod("getSelected").invoke(column) as Boolean
            }
        }
    }

    private fun selectionReport(view: ReadView, pane: androidx.fragment.app.Fragment?): CompletableFuture<String> {
        val page = view.curPage
        val lines = lines(page.textPage)
        val rows = lines.mapIndexed { row, line -> columns(page.textPage, row, line) }
        val row = rows.indices.first { i ->
            i < rows.lastIndex && rows[i].any { "😀" in it.text.orEmpty() }
        }
        val columns = rows[row]
        val next = rows[row + 1]
        val text = rows.flatten().filter { it.text != null }
        val header = "page ${page.textPage.index} row $row"
        val y = page.headerHeight + (lines[row].top + lines[row].bottom) / 2
        val points = columns.flatMap { listOf(it.start, (it.start + it.end) / 2, it.end) }
        val hits = CompletableFuture<List<*>>()
        if (pane != null) {
            inspectFlutter(pane, "readerSurface", "selectionHits", points.map { listOf(it, y) }, hits)
        } else {
            val methods = listOf("longPress", "selectText").map {
                page.javaClass.getMethod(it, Float::class.java, Float::class.java, Function1::class.java)
            }
            hits.complete(points.flatMap { x ->
                methods.map { method ->
                    var hit: IntArray? = null
                    val record: (TextPos) -> Unit = { hit = intArrayOf(0, it.relativePagePos, it.lineIndex, it.columnIndex, 0) }
                    method.invoke(page, x, y, record)
                    hit
                }
            })
        }
        val report = buildString {
            try {
                page.cancelSelect()
                fun select(start: Int, first: Int, end: Int, last: Int) {
                    val from = TextPos(0, start, first)
                    val to = TextPos(0, end, last)
                    if (pane == null) {
                        page.javaClass.getMethod("selectStartMoveIndex", TextPos::class.java).invoke(page, from)
                        page.javaClass.getMethod("selectEndMoveIndex", TextPos::class.java).invoke(page, to)
                    } else {
                        page.select(from, to)
                    }
                    val mark = checkNotNull(page.createBookmark())
                    assertEquals(page.selectedText, mark.bookText)
                    appendLine("$start:$first-$end:$last ${mark.chapterIndex}:${mark.chapterPos} ${mark.chapterName}")
                    appendLine(text.indices.filter { text[it].selected() })
                    appendLine(page.selectedText.map { it.code })
                }
                select(row, 0, row, columns.lastIndex)
                check("😀" in page.selectedText)
                select(row, 1, row + 1, next.lastIndex)
                select(row, columns.size, row + 1, 0)
                select(row, 0, row + 1, -1)
                select(row + 1, 0, row, 0)
            } finally {
                page.cancelSelect()
            }
            check(text.none { it.selected() })
        }
        return hits.thenApply { results ->
            check(results.size == points.size * 2)
            buildString {
                appendLine(header)
                var drags = 0
                for ((i, x) in points.withIndex()) {
                    append("x ${x.toRawBits()}")
                    val press = results[2 * i] as IntArray?
                    if (press != null && press[4] == 0) append(" press ${press[2]}:${press[3]}")
                    val drag = results[2 * i + 1] as IntArray?
                    if (drag != null) {
                        drags++
                        append(" drag ${drag[2]}:${drag[3]}")
                    }
                    appendLine()
                }
                check(drags > 0)
                append(report)
            }
        }
    }

    private fun speechSettings(scenario: ActivityScenario<ReadBookActivity>) {
        val context = instrumentation.targetContext
        val prefs = context.defaultSharedPreferences
        val focus = "ignoreAudioFocus"
        val phone = "pauseReadAloudWhilePhoneCalls"
        val initial = prefs.all
        val focusTitle = context.getString(R.string.ignore_audio_focus_title)
        val phoneTitle = context.getString(R.string.pause_read_aloud_while_phone_calls_title)
        fun toggle(title: String, key: String, expected: Boolean) {
            clickLabel(title)
            val end = SystemClock.elapsedRealtime() + 5000
            while (prefs.all[key] != expected && SystemClock.elapsedRealtime() < end) SystemClock.sleep(50)
            assertEquals(key, expected, prefs.all[key])
        }
        try {
            check(prefs.edit().putBoolean(focus, false).putBoolean(phone, false).commit())
            for (reopen in listOf(false, true)) {
                val dialog = ReadAloudConfigDialog()
                scenario.onActivity { dialog.show(it.supportFragmentManager, "aloudConfig") }
                try {
                    expectVisible(context.getString(R.string.aloud_config), focusTitle, phoneTitle)
                    assertEquals(reopen, prefs.all[focus])
                    assertEquals(reopen, prefs.all[phone])
                    if (reopen) {
                        toggle(focusTitle, focus, false)
                        screenshot("aloudDisabled")
                        assertEquals(true, prefs.all[phone])
                    } else {
                        screenshot("aloudConfig")
                        toggle(focusTitle, focus, true)
                        screenshot("aloudEnabled")
                        toggle(phoneTitle, phone, true)
                    }
                } finally {
                    scenario.onActivity { dialog.dismissNow() }
                }
            }
        } finally {
            val restore = prefs.edit()
            for (key in listOf(focus, phone)) {
                val saved = initial[key]
                if (saved is Boolean) restore.putBoolean(key, saved) else restore.remove(key)
            }
            check(restore.commit())
        }
    }

    private fun checkReaderCanvas(reader: ReadView) {
        val view = reader.curPage
        val before = ChapterProvider.contentPaint.color
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        try {
            view.draw(Canvas(bitmap))
            val pixels = IntArray(view.width * view.height)
            bitmap.getPixels(pixels, 0, view.width, 0, 0, view.width, view.height)
            check(pixels.any { it != pixels[0] }) { "Blank system screenshot layer" }
            assertEquals(before, ChapterProvider.contentPaint.color)
        } finally {
            bitmap.recycle()
        }
    }

    private fun checkInkTimer(scenario: ActivityScenario<ReadBookActivity>) {
        val ink = AppConfig.isEInkMode
        val context = instrumentation.targetContext
        val density = context.resources.displayMetrics.density
        for (velocity in listOf(-18000, -2500, -52, 0, 53, 2048, 19000)) {
            val reference = android.widget.Scroller(context)
            reference.fling(0, 125, 0, velocity, 0, 0, -6400, 6400)
            val result = checkNotNull(NativeCore.readerFling(125, velocity, 640, density,
                android.view.ViewConfiguration.getScrollFriction()))
            assertEquals(reference.duration, result[0])
            assertEquals(reference.finalY, 125 + result[1])
        }
        fun change(running: Boolean, timer: Boolean, action: (com.farfarfun.funread.ui.book.read.page.AutoPager) -> Unit) {
            var revision: Int? = null
            scenario.onActivity { activity ->
                val pager = checkNotNull(activity.findViewById<ReadView>(R.id.read_view)).autoPager
                action(pager)
                assertEquals(running, pager.isRunning)
                if (running) revision = pager.revision
            }
            val deadline = SystemClock.elapsedRealtime() + 5000
            do {
                val result = java.util.concurrent.CompletableFuture<List<*>>()
                scenario.onActivity { activity ->
                    val pane = checkNotNull(activity.supportFragmentManager.findFragmentById(R.id.read_view))
                    inspectFlutter(pane, "readerSurface", "motion", null, result)
                }
                val status = result.get(5, java.util.concurrent.TimeUnit.SECONDS)
                if (status.first() == revision) {
                    assertEquals(listOf(revision, timer, false), status)
                    return
                }
                SystemClock.sleep(30)
            } while (SystemClock.elapsedRealtime() < deadline)
            error("Flutter timer did not reach revision " + revision)
        }
        try {
            AppConfig.isEInkMode = true
            change(true, true) { check(!it.isRunning); it.start() }
            change(true, false) { it.pause(); it.reset() }
            change(true, true) { it.resume() }
            change(false, false) { it.stop(); it.resume() }
        } finally {
            scenario.onActivity { activity ->
                checkNotNull(activity.findViewById<ReadView>(R.id.read_view)).autoPager.stop()
            }
            AppConfig.isEInkMode = ink
        }
    }

    private fun hardwareTurns(scenario: ActivityScenario<ReadBookActivity>) {
        val prefs = instrumentation.targetContext.defaultSharedPreferences
        val initial = prefs.all
        val second = ReadBook.durChapterPos
        check(second > 0)
        fun press(code: Int, repeat: Int, expected: Int) {
            scenario.onActivity { activity ->
                val now = SystemClock.uptimeMillis()
                check(activity.onKeyDown(code, KeyEvent(now, now, KeyEvent.ACTION_DOWN, code, repeat)))
            }
            val end = SystemClock.elapsedRealtime() + 5000
            // stopScroll posts the running flag reset after the position changes.
            var previouslySettled = false
            while (SystemClock.elapsedRealtime() < end) {
                var settled = false
                scenario.onActivity { activity ->
                    val view = checkNotNull(activity.findViewById<ReadView>(R.id.read_view))
                    val idle = if (phase == "upgrade") !view.motion.running else {
                        val delegate = checkNotNull(view.javaClass.getMethod("getPageDelegate").invoke(view))
                        fun flag(name: String): Boolean {
                            return delegate.javaClass.getMethod(name).invoke(delegate) as Boolean
                        }
                        !flag("isStarted") && !flag("isRunning")
                    }
                    settled = idle && ReadBook.durChapterPos == expected
                }
                if (settled && previouslySettled) return
                previouslySettled = settled
                SystemClock.sleep(50)
            }
            error("Reader key $code repeat $repeat expected $expected but reached ${ReadBook.durChapterPos}")
        }
        try {
            check(prefs.edit().putBoolean("volumeKeyPage", false).putBoolean("keyPageOnLongPress", false)
                .putString("prevKeyCodes", "24,93").putString("nextKeyCodes", "93").commit())
            // Both lists contain PAGE_DOWN. The first binding wins, even over the default.
            if (phase == "upgrade") {
                // Send a real touch through Flutter, then verify the hardware turn shares its position.
                fun swipe(start: Float, end: Float, expected: Int) {
                    scenario.onActivity { activity ->
                        val view = checkNotNull(activity.findViewById<ReadView>(R.id.read_view))
                        val time = SystemClock.uptimeMillis() - 120
                        fun touch(action: Int, step: Int) {
                            val x = view.width * (start + (end - start) * step / 4f)
                            val finger = MotionEvent.PointerProperties().apply {
                                id = 0
                                toolType = MotionEvent.TOOL_TYPE_FINGER
                            }
                            val point = MotionEvent.PointerCoords().apply {
                                this.x = x
                                y = view.height / 2f
                                pressure = 1f
                                size = 1f
                            }
                            val event = MotionEvent.obtain(time, time + step * 30, action, 1,
                                arrayOf(finger), arrayOf(point), 0, 0, 1f, 1f, 0, 0,
                                android.view.InputDevice.SOURCE_TOUCHSCREEN, 0)
                            try {
                                check(view.dispatchTouchEvent(event))
                            } finally {
                                event.recycle()
                            }
                        }
                        touch(MotionEvent.ACTION_DOWN, 0)
                        for (i in 1..3) touch(MotionEvent.ACTION_MOVE, i)
                        touch(MotionEvent.ACTION_UP, 4)
                    }
                    val until = SystemClock.elapsedRealtime() + 5000
                    while (SystemClock.elapsedRealtime() < until) {
                        var settled = false
                        scenario.onActivity {
                            val view = checkNotNull(it.findViewById<ReadView>(R.id.read_view))
                            settled = !view.motion.running && ReadBook.durChapterPos == expected
                        }
                        if (settled) return
                        SystemClock.sleep(40)
                    }
                    error("Touch turn expected $expected but reached ${ReadBook.durChapterPos}")
                }
                swipe(.2f, .8f, 0)
                swipe(.8f, .2f, second)
            }
            press(KeyEvent.KEYCODE_PAGE_DOWN, 1, second)
            press(KeyEvent.KEYCODE_PAGE_DOWN, 0, 0)
            press(KeyEvent.KEYCODE_SPACE, 0, second)
            check(prefs.edit().putBoolean("keyPageOnLongPress", true).commit())
            press(KeyEvent.KEYCODE_VOLUME_UP, 1, 0)
            press(KeyEvent.KEYCODE_SPACE, 1, second)
        } finally {
            val restore = prefs.edit()
            for (key in listOf("volumeKeyPage", "keyPageOnLongPress", "prevKeyCodes", "nextKeyCodes")) {
                when (val saved = initial[key]) {
                    is Boolean -> restore.putBoolean(key, saved)
                    is String -> restore.putString(key, saved)
                    else -> restore.remove(key)
                }
            }
            check(restore.commit())
        }
    }

    private fun pageKeys(scenario: ActivityScenario<ReadBookActivity>) {
        val context = instrumentation.targetContext
        val prefs = context.defaultSharedPreferences
        val prev = "24,24, 92,"
        val next = "025,93"
        fun restore() {
            check(prefs.edit().putString("prevKeyCodes", prev).putString("nextKeyCodes", next).commit())
        }
        fun verify(previous: String, following: String) {
            assertEquals(previous, prefs.all["prevKeyCodes"])
            assertEquals(following, prefs.all["nextKeyCodes"])
            scenario.onActivity { activity ->
                assertEquals(previous.isNotEmpty(), activity.isPrevKey(24))
                assertEquals(previous.endsWith(",92"), activity.isPrevKey(92))
                assertEquals(following.isNotEmpty(), activity.isNextKey(93))
                check(!activity.isNextKey(25))
            }
        }
        if (phase == "repeat") {
            check(!prefs.contains("prevKeyCodes") && !prefs.contains("nextKeyCodes"))
            scenario.onActivity { check(!it.isPrevKey(24) && !it.isNextKey(93)) }
            restore()
        }
        verify(prev, next)
        val title = context.getString(R.string.custom_page_key)
        val reset = context.getString(R.string.reset)
        val ok = context.getString(R.string.ok)
        fun edit(save: Boolean, action: (PageKeyDialog) -> Unit) {
            val closed = CountDownLatch(1)
            lateinit var keys: PageKeyDialog
            scenario.onActivity {
                keys = PageKeyDialog(it)
                keys.setOnDismissListener { closed.countDown() }
                keys.show()
            }
            try {
                action(keys)
                if (save) clickLabel(ok) else scenario.onActivity { keys.dismiss() }
                check(closed.await(5, TimeUnit.SECONDS)) { "Page keys did not close" }
            } finally {
                scenario.onActivity { if (keys.isShowing) keys.dismiss() }
            }
        }
        try {
            for (save in listOf(false, true)) {
                edit(save) { keys ->
                    expectVisible(title, prev, next, reset, ok)
                    if (!save) screenshot("keys")
                    for ((value, code) in listOf(prev to 92, next to 93)) {
                        focusField(value)
                        instrumentation.waitForIdleSync()
                        scenario.onActivity {
                            check(keys.onKeyDown(code, KeyEvent(KeyEvent.ACTION_DOWN, code)))
                        }
                        expectVisible(if (value.endsWith(',')) "$value$code" else "$value,$code")
                    }
                    verify(prev, next)
                }
                if (save) verify("${prev}92", "$next,93") else verify(prev, next)
            }
            for (save in listOf(false, true)) {
                edit(save) {
                    expectVisible(title, "${prev}92", "$next,93", reset, ok)
                    clickLabel(reset)
                    expectVisible(title, ok, absent = prev)
                    expectVisible(title, ok, absent = next)
                    verify("${prev}92", "$next,93")
                }
                if (save) verify("", "") else verify("${prev}92", "$next,93")
            }
        } finally {
            restore()
        }
    }

    private fun readerChoices(scenario: ActivityScenario<ReadBookActivity>, auto: AutoReadDialog) {
        val context = instrumentation.targetContext
        val book = checkNotNull(ReadBook.book)
        val previous = book.config.pageAnim
        val style = book.getImageStyle()
        val speed = context.getString(R.string.auto_page_speed)
        val labels = listOf(R.string.btn_default_s, R.string.page_anim_cover, R.string.page_anim_slide,
            R.string.page_anim_simulation, R.string.page_anim_scroll, R.string.page_anim_none).map { context.getString(it) }
        try {
            for (index in listOf(-1, 5, 0)) {
                clickLabel(context.getString(R.string.setting))
                expectVisible(*labels.toTypedArray())
                if (index == -1) {
                    screenshot("pageAnimation")
                    instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                } else clickLabel(labels[index])
                expectVisible(speed)
                assertEquals(if (index == -1) previous else index - 1, book.config.pageAnim)
            }
            scenario.onActivity { activity ->
                auto.dismissNow()
                if (!activity.originalMenu("image_style")) activity.runReaderCommand("image_style")
            }
            expectVisible(Book.imgStyleDefault, Book.imgStyleFull, Book.imgStyleText, Book.imgStyleSingle)
            screenshot("imageStyle")
            clickLabel(Book.imgStyleSingle)
            val until = SystemClock.elapsedRealtime() + 5000
            while (book.getImageStyle() != Book.imgStyleSingle && SystemClock.elapsedRealtime() < until) {
                SystemClock.sleep(50)
            }
            scenario.onActivity {
                assertEquals(Book.imgStyleSingle, book.getImageStyle())
                assertEquals(0, book.config.pageAnim)
            }
        } finally {
            scenario.onActivity { activity ->
                if (auto.isAdded) auto.dismissNow()
                book.setImageStyle(style)
                book.setPageAnim(previous)
                if (phase == "upgrade") activity.upPageAnim()
                else activity.javaClass.getMethod("upPageAnim", Boolean::class.javaPrimitiveType).invoke(activity, false)
                ReadBook.loadContent(false)
            }
        }
    }

    private fun offlineReading(url: String) {
        val origin = url.substringBeforeLast('/')
        val text = (1..80).joinToString("\n") { "第${it}段，甲😀乙𠮷。A short sentence with punctuation." }
        if (phase == "original") {
            val source = BookSource(bookSourceUrl = origin, bookSourceName = "Local fixture")
            val book = Book(
                bookUrl = url, name = "Offline Reader", author = "Tester", origin = origin,
                originName = source.bookSourceName, tocUrl = "$url/chapters", intro = "Local copy",
                totalChapterNum = 1, durChapterTitle = "Offline text", latestChapterTitle = "Offline text"
            )
            val chapter = BookChapter(url = "$url/1", bookUrl = url, title = "Offline text")
            appDb.bookSourceDao.insert(source)
            appDb.bookDao.insert(book)
            appDb.bookChapterDao.insert(chapter)
            BookHelp.saveText(book, chapter, text)
        }
        val saved = checkNotNull(appDb.bookDao.getBook(url))
        val chapter = checkNotNull(appDb.bookChapterDao.getChapter(url, 0))
        assertEquals(0, saved.durChapterIndex)
        val savedPosition = directory.resolve("saved-position.txt")
        val expectedPosition = if (phase == "original") 0 else savedPosition.readText().toInt()
        assertEquals(expectedPosition, saved.durChapterPos)
        assertEquals(text, BookHelp.getContent(saved, chapter))
        capture(BookInfoActivity::class.java, "info", saved.name, saved.originName, url = url)
        capture(TocActivity::class.java, "chapters", "Offline text(1/1)", url = url)
        val intent = Intent(instrumentation.targetContext, ReadBookActivity::class.java)
            .putExtra("bookUrl", url).putExtra("chapterChanged", true)
        ActivityScenario.launch<ReadBookActivity>(intent).use {
            val deadline = SystemClock.elapsedRealtime() + 30000
            while (ReadBook.curTextChapter?.isCompleted != true && SystemClock.elapsedRealtime() < deadline) {
                instrumentation.waitForIdleSync()
                SystemClock.sleep(100)
            }
            val layout = checkNotNull(ReadBook.curTextChapter)
            check(layout.isCompleted && layout.pageSize > 1)
            check(layout.pages.joinToString("") { it.text }.contains("甲😀乙𠮷"))
            val positions = buildString {
                for (page in layout.pages) {
                    appendLine("page ${page.index} ${page.chapterPosition} ${page.charSize}")
                    for ((row, line) in lines(page).withIndex()) {
                        appendLine("line ${line.metrics}")
                        val cells = columns(page, row, line)
                        appendLine(cells.joinToString(" ") { "${it.start.toRawBits()}:${it.end.toRawBits()}" })
                        appendLine((-1..cells.size).joinToString(" ") { page.getPosByLineColumn(row, it).toString() })
                    }
                    for (position in listOf(page.chapterPosition - 1, page.chapterPosition,
                        page.chapterPosition + 1, page.chapterPosition + page.charSize)) {
                        appendLine("$position ${layout.getPageIndexByCharIndex(position)} " +
                            "${layout.getPrevPageLength(position)} ${layout.getNextPageLength(position)}")
                    }
                }
                val digest = MessageDigest.getInstance("SHA-256")
                fun bounds(split: Boolean): List<IntRange> {
                    if (phase == "upgrade") {
                        val spans = layout.spans(split)
                        return List(spans.size / 4) { spans[it * 4]..spans[it * 4 + 2] }
                    }
                    val items = layout.javaClass.getMethod("getParagraphs", java.lang.Boolean.TYPE)
                        .invoke(layout, split) as List<*>
                    return items.map { checkNotNull(it).javaClass.getMethod("getChapterIndices").invoke(it) as IntRange }
                }
                for (split in listOf(false, true)) for (span in bounds(split)) {
                    for (pos in listOf(span.first - 1, span.first, span.last, span.last + 1)) {
                        appendLine("paragraph $split $pos ${layout.getParagraphNum(pos, split)}")
                    }
                }
                for (split in listOf(false, true)) for (end in listOf(1, layout.lastIndex)) {
                    val speech = layout.getNeedReadAloud(0, split, 0, end)
                    appendLine("speech $split $end ${speech.length} " +
                        digest.digest(speech.toByteArray(Charsets.UTF_16BE)).contentToString())
                }
                instrumentation.runOnMainSync {
                    for (page in layout.pages) {
                        val samples = lines(page)
                        for (pos in listOf(-1, 0, page.charSize / 2, page.charSize - 1, page.charSize)) {
                            page.upPageAloudSpan(pos)
                            appendLine("span ${page.index} $pos " +
                                samples.indices.filter { row ->
                                    val line = samples[row].original
                                    if (line == null) row in page.reading
                                    else line.javaClass.getMethod("isReadAloud").invoke(line) == true
                                })
                        }
                        page.removePageAloudSpan()
                    }
                }
            }
            val search = buildString {
                it.onActivity { activity ->
                    val reader = ViewModelProvider(activity)[ReadBookViewModel::class.java]
                    val previous = reader.searchContentQuery
                    try {
                        for (query in listOf("甲😀", "😀乙𠮷", "A short", "。", "missing")) {
                            reader.searchContentQuery = query
                            for (index in listOf(0, 1, 7, 42, 79, 80)) {
                                val result = SearchResult(query = query, resultCountWithinChapter = index)
                                val hit = reader.searchResultPositions(layout, result)
                                appendLine("hit $query $index ${hit.toList()}")
                            }
                        }
                    } finally {
                        reader.searchContentQuery = previous
                    }
                }
            }
            directory.resolve("$phase-positions.txt").writeText(positions + search)
            assertEquals(expectedPosition, ReadBook.durChapterPos)
            if (phase == "upgrade") {
                val frameDeadline = SystemClock.elapsedRealtime() + 10000
                var painted = false
                while (!painted && SystemClock.elapsedRealtime() < frameDeadline) {
                    it.onActivity { activity ->
                        val reader = checkNotNull(activity.findViewById<ReadView>(R.id.read_view))
                        painted = reader.curPage.flutterPaints
                        if (painted) checkReaderCanvas(reader)
                    }
                    if (!painted) SystemClock.sleep(50)
                }
                check(painted) { "Timed out waiting for the Flutter reader surface" }
            }
            screenshot("reader")
            if (phase == "original") {
                val second = layout.getReadLength(1)
                check(second > 0)
                it.onActivity { check(ReadBook.moveToNextPage()) }
                val saveDeadline = SystemClock.elapsedRealtime() + 10000
                while (appDb.bookDao.getBook(url)?.durChapterPos != second &&
                    SystemClock.elapsedRealtime() < saveDeadline) SystemClock.sleep(50)
                assertEquals(second, appDb.bookDao.getBook(url)?.durChapterPos)
                savedPosition.writeText(second.toString())
            } else {
                lateinit var selection: CompletableFuture<String>
                lateinit var curl: CompletableFuture<String>
                lateinit var bindings: String
                it.onActivity { activity ->
                    val view = checkNotNull(activity.findViewById<ReadView>(R.id.read_view))
                    val pane = if (phase == "upgrade") {
                        checkNotNull(activity.supportFragmentManager.findFragmentById(R.id.read_view))
                    } else null
                    selection = selectionReport(view, pane)
                    curl = curlReport(view, pane)
                    bindings = tipsReport(view)
                    check(view.fillPage(PageDirection.PREV))
                    assertEquals(0, ReadBook.durChapterPos)
                    check(!view.fillPage(PageDirection.PREV))
                    assertEquals(0, ReadBook.durChapterPos)
                    check(view.fillPage(PageDirection.NEXT))
                    assertEquals(expectedPosition, ReadBook.durChapterPos)
                }
                directory.resolve("$phase-selection.txt").writeText(selection.get(10, java.util.concurrent.TimeUnit.SECONDS))
                directory.resolve("$phase-curl.txt").writeText(curl.get(10, java.util.concurrent.TimeUnit.SECONDS))
                directory.resolve("$phase-tips.txt").writeText(bindings)
                val context = instrumentation.targetContext
                val prefs = context.defaultSharedPreferences
                pageKeys(it)
                hardwareTurns(it)
                if (phase == "upgrade") checkInkTimer(it)
                val auto = AutoReadDialog()
                it.onActivity { activity -> auto.show(activity.supportFragmentManager, "auto") }
                expectVisible(context.getString(R.string.auto_page_speed), context.getString(R.string.stop))
                screenshot("auto")
                readerChoices(it, auto)
                val helpKey = "readMenuHelpVersion"
                val oldHelp = LocalConfig.all[helpKey] as? Int
                try {
                    check(LocalConfig.edit().putInt(helpKey, 1).commit())
                    it.onActivity { activity -> activity.showMenuBar() }
                    val aloud = context.getString(R.string.read_aloud)
                    expectVisible(context.getString(R.string.search_content), context.getString(R.string.auto_next_page),
                        context.getString(R.string.replace_rule_title), context.getString(R.string.dark_theme))
                    expectVisible(context.getString(R.string.previous_chapter), context.getString(R.string.next_chapter),
                        context.getString(R.string.chapter_list), aloud, context.getString(R.string.interface_setting),
                        context.getString(R.string.setting))
                    screenshot("readerMenu")
                    readerPrompts(it, ::screenshot)
                    clickLabel(aloud, hold = true)
                } finally {
                    val restore = LocalConfig.edit()
                    if (oldHelp == null) restore.remove(helpKey) else restore.putInt(helpKey, oldHelp)
                    check(restore.commit())
                }
                expectVisible(context.getString(R.string.read_aloud_speed), context.getString(R.string.flow_sys),
                    context.getString(R.string.timer_m, prefs.getInt("ttsTimer", 0)))
                screenshot("playback")
                val timer = context.getString(R.string.timer_m, prefs.getInt("ttsTimer", 0))
                clickLabel(timer)
                expectVisible("设定时间", "0 分钟", "5 分钟", "10 分钟", "15 分钟", "30 分钟", "60 分钟", "90 分钟", "180 分钟")
                screenshot("playbackTimer")
                instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                expectVisible(context.getString(R.string.read_aloud_speed), timer, absent = "设定时间")
                it.onActivity { activity ->
                    activity.supportFragmentManager.fragments.filterIsInstance<ReadAloudDialog>().single().dismissNow()
                }
                assertEquals(expectedPosition, ReadBook.durChapterPos)
                val converter = "chineseConverterType"
                val oldConverter = prefs.all[converter] as? Int
                val effective = com.farfarfun.funread.ui.book.read.EffectiveReplacesDialog()
                try {
                    check(prefs.edit().putInt(converter, 1).commit())
                    it.onActivity { activity -> effective.show(activity.supportFragmentManager, "effective") }
                    try {
                        expectVisible(context.getString(R.string.effective_replaces), "繁简转换")
                    } finally {
                        screenshot("effective")
                    }
                    clickLabel("繁简转换")
                    val current = context.resources.getStringArray(R.array.chinese_mode)[1]
                    expectVisible(context.getString(R.string.chinese_converter), current)
                    clickLabel(current)
                    expectVisible(context.getString(R.string.effective_replaces))
                    assertEquals(1, prefs.all[converter])
                } finally {
                    it.onActivity { if (effective.isAdded) effective.dismissNow() }
                    val restore = prefs.edit()
                    if (oldConverter == null) restore.remove(converter) else restore.putInt(converter, oldConverter)
                    check(restore.commit())
                }
                val results = listOf(SearchResult(query = "甲"), SearchResult(query = "雪"))
                it.onActivity { activity ->
                    val menu = if (phase == "upgrade") {
                        check(activity.findViewById<android.view.View>(R.id.search_menu) == null)
                        check(activity.findViewById<android.view.View>(R.id.read_menu) == null)
                        activity.searchMenu
                    } else {
                        val original: Any = checkNotNull(activity.findViewById<android.view.View>(R.id.search_menu))
                        original as SearchMenu
                    }
                    activity.isShowingSearchResult = true
                    menu.upSearchResultList(results)
                    menu.updateSearchResultIndex(-1)
                    assertEquals(results.first(), menu.selectedSearchResult)
                    menu.updateSearchResultIndex(results.size)
                    assertEquals(results.first(), menu.previousSearchResult)
                    assertEquals(results.last(), menu.selectedSearchResult)
                    menu.runMenuIn()
                }
                val mainMenu = context.getString(R.string.main_menu)
                expectVisible("结果", mainMenu, "退出", "当前章节", "Offline text")
                screenshot("readerSearch")
                clickLabel("退出")
                val exitDeadline = SystemClock.elapsedRealtime() + 5000
                var showing = true
                while (showing && SystemClock.elapsedRealtime() < exitDeadline) {
                    SystemClock.sleep(50)
                    it.onActivity { activity -> showing = activity.isShowingSearchResult }
                }
                check(!showing)
                assertEquals(expectedPosition, ReadBook.durChapterPos)
                val style = ReadStyleDialog()
                val oldIndent = ReadBookConfig.config.paragraphIndent
                try {
                    it.onActivity { activity -> style.show(activity.supportFragmentManager, "readStyle") }
                    val indent = context.getString(R.string.text_indent)
                    val animation = context.getString(R.string.page_anim)
                    expectVisible(indent, animation, context.getString(R.string.text_size))
                    screenshot("readerStyle")
                    fontPickerFixture(::screenshot, true) { clickLabel(context.getString(R.string.text_font)) }
                    val options = context.resources.getStringArray(R.array.indent)
                    val next = if (oldIndent == "　") 2 else 1
                    clickLabel(indent)
                    expectVisible(options[1], options[2])
                    screenshot("readerIndent")
                    clickLabel(options[next])
                    expectVisible(indent, animation, absent = options[next])
                    assertEquals("　".repeat(next), ReadBookConfig.config.paragraphIndent)
                    if (oldIndent.length in options.indices && oldIndent.all { c -> c == '　' }) {
                        clickLabel(indent)
                        expectVisible(options[oldIndent.length], options[1])
                        clickLabel(options[oldIndent.length])
                        expectVisible(indent, animation, absent = options[1])
                        assertEquals(oldIndent, ReadBookConfig.config.paragraphIndent)
                    }
                } finally {
                    it.onActivity {
                        ReadBookConfig.config.paragraphIndent = oldIndent
                        if (style.isAdded) style.dismissNow()
                    }
                }
                val background = BgTextConfigDialog()
                val savedStyle = ReadBookConfig.durConfig
                val originalName = savedStyle.name
                val before = "CI Style"
                val after = "夜间 雪"
                try {
                    it.onActivity { activity ->
                        savedStyle.name = before
                        background.show(activity.supportFragmentManager, "readerBackground")
                    }
                    val restore = context.getString(R.string.restore)
                    val alpha = context.getString(R.string.bg_alpha)
                    expectVisible(before, restore, alpha, context.getString(R.string.text_underline))
                    screenshot("readerBackground")
                    for (save in listOf(false, true)) {
                        clickLabel(context.getString(R.string.edit))
                        expectVisible(context.getString(R.string.style_name), before, context.getString(R.string.ok))
                        if (!save) screenshot("readerStyleName")
                        changeField(before, after)
                        clickLabel(context.getString(if (save) R.string.ok else R.string.cancel), ignoreCase = true)
                        val name = if (save) after else before
                        expectVisible(name, restore, alpha)
                        assertEquals(name, savedStyle.name)
                    }
                    readerStyleArchive(background)
                } finally {
                    it.onActivity {
                        savedStyle.name = originalName
                        if (background.isAdded) background.dismissNow()
                    }
                }
                val more = MoreConfigDialog()
                val lightKey = "keep_light"
                val oldLight = prefs.getString(lightKey, null)
                try {
                    check(prefs.edit().putString(lightKey, "0").commit())
                    it.onActivity { activity -> more.show(activity.supportFragmentManager, "more") }
                    val keepLight = context.getString(R.string.keep_light)
                    val labels = context.resources.getStringArray(R.array.screen_time_out)
                    expectVisible(context.getString(R.string.screen_direction), keepLight, labels[0])
                    if (phase == "upgrade") it.onActivity {
                        val pane = more.childFragmentManager.fragments.single()
                        check(pane.id == R.id.dialog_flutter_content && pane.isResumed)
                    }
                    screenshot("readerSettings")
                    clickLabel(keepLight)
                    expectVisible(labels[1])
                    screenshot("keepLight")
                    clickLabel(labels[1])
                    expectVisible(context.getString(R.string.screen_direction), keepLight, labels[1])
                    assertEquals("60", prefs.getString(lightKey, null))
                    val scenario = it
                    fun checkWindow(index: Int, expected: Boolean) {
                        clickLabel(keepLight)
                        expectVisible(labels[index])
                        clickLabel(labels[index])
                        expectVisible(keepLight, labels[index])
                        instrumentation.waitForIdleSync()
                        scenario.onActivity { activity ->
                            val flags = activity.window.attributes.flags
                            assertEquals(expected, flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON != 0)
                        }
                    }
                    checkWindow(labels.lastIndex, true)
                    checkWindow(0, false)
                } finally {
                    it.onActivity { if (more.isAdded) more.dismissNow() }
                    check(prefs.edit().putString(lightKey, oldLight).commit())
                }
                val padding = PaddingConfigDialog()
                it.onActivity { activity -> padding.show(activity.supportFragmentManager, "padding") }
                expectVisible(context.getString(R.string.header), context.getString(R.string.showLine),
                    context.getString(R.string.padding_top))
                screenshot("padding")
                it.onActivity { padding.dismissNow() }
                val tips = TipConfigDialog()
                it.onActivity { activity -> tips.show(activity.supportFragmentManager, "tips") }
                expectVisible(context.getString(R.string.body_title), context.getString(R.string.title_center),
                    context.getString(R.string.title_font_size))
                screenshot("tips")
                it.onActivity { tips.dismissNow() }
                speechSettings(it)
                it.onActivity { activity -> activity.showClickRegionalConfig() }
                expectVisible(context.getString(R.string.click_regional_config), context.getString(R.string.menu),
                    context.getString(R.string.prev_page), context.getString(R.string.next_page))
                screenshot("grid")
                val centerKey = "clickActionMiddleCenter"
                val originalCenter = prefs.all[centerKey] as? Int
                val gridTitle = context.getString(R.string.click_regional_config)
                val chooser = context.getString(R.string.select_action)
                val menuAction = context.getString(R.string.menu)
                val noAction = context.getString(R.string.non_action)
                try {
                    clickLabel(menuAction)
                    expectVisible(chooser, noAction)
                    instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    expectVisible(gridTitle, menuAction, absent = chooser)
                    assertEquals(originalCenter, prefs.all[centerKey])
                    clickLabel(menuAction)
                    expectVisible(chooser, noAction)
                    clickLabel(noAction)
                    expectVisible(gridTitle, noAction, absent = chooser)
                    assertEquals(-1, prefs.getInt(centerKey, 0))
                    clickLabel(noAction)
                    expectVisible(chooser, menuAction)
                    clickLabel(menuAction)
                    expectVisible(gridTitle, menuAction, absent = chooser)
                    assertEquals(0, prefs.getInt(centerKey, -1))
                } finally {
                    val restore = prefs.edit()
                    if (originalCenter == null) restore.remove(centerKey) else restore.putInt(centerKey, originalCenter)
                    check(restore.commit())
                }
                for (cancel in listOf(false, true)) {
                    val editor = com.farfarfun.funread.ui.book.read.ContentEditDialog()
                    it.onActivity { activity -> editor.show(activity.supportFragmentManager, "chapterEditor") }
                    expectVisible("甲😀乙𠮷", "Offline text")
                    if (!cancel) {
                        screenshot("chapterEditor")
                        // v1.3.1 requires both files. The upgraded editor must move the original itself.
                        val renamed = chapter.copy(title = "CI New Title 😀")
                        check(!BookHelp.hasContent(saved, renamed))
                        if (phase != "upgrade") BookHelp.saveText(saved, renamed, text)
                        try {
                            for ((old, new) in listOf(chapter to renamed, renamed to chapter)) {
                                clickLabel(old.title)
                                expectVisible(context.getString(R.string.edit), old.title)
                                if (old === chapter) screenshot("chapterTitle")
                                changeFieldAndWait(old.title, new.title)
                                clickLabel(context.getString(android.R.string.ok), ignoreCase = true)
                                val savedBy = SystemClock.elapsedRealtime() + 10000
                                while (appDb.bookChapterDao.getChapter(url, 0)?.title != new.title &&
                                    SystemClock.elapsedRealtime() < savedBy) {
                                    com.farfarfun.funread.constant.AppLog.logs.firstOrNull {
                                        it.second == "修改章节标题失败"
                                    }?.third?.let { throw it }
                                    SystemClock.sleep(100)
                                }
                                assertEquals(new.title, appDb.bookChapterDao.getChapter(url, 0)?.title)
                                expectVisible(new.title, "甲😀乙𠮷")
                                if (phase == "upgrade") {
                                    assertEquals(text, BookHelp.getContent(saved, new))
                                    check(!java.io.File(BookHelp.cachePath, saved.getFolderName() + "/" + old.getFileName()).exists())
                                }
                            }
                        } finally {
                            if (phase == "upgrade") {
                                val current = checkNotNull(appDb.bookChapterDao.getChapter(url, 0))
                                if (current.title == renamed.title) {
                                    com.farfarfun.funread.api.ChapterEdit(saved, current).rename(chapter.title)
                                }
                            } else {
                                appDb.bookChapterDao.update(chapter)
                                BookHelp.delContent(saved, renamed)
                            }
                        }
                    }
                    val modified = "$text\n手工编辑😀" + if (cancel) "取消" else ""
                    try {
                        // ACTION_SET_TEXT can update accessibility before Flutter receives the edit.
                        changeFieldAndWait("甲😀乙𠮷", modified)
                        if (phase == "upgrade") {
                            it.onActivity { assertEquals(modified, editor.viewModel.content) }
                        }
                        if (cancel) {
                            it.onActivity { editor.requireDialog().cancel() }
                        } else {
                            clickLabel(context.getString(R.string.action_save))
                        }
                        // v1.3.1 closes the cache file before updating the chapter row.
                        val count = com.farfarfun.funread.utils.StringUtils.wordCountFormat(modified.length)
                        val until = SystemClock.elapsedRealtime() + 10000
                        fun committed() = BookHelp.getContent(saved, chapter) == modified &&
                            appDb.bookChapterDao.getChapter(url, 0)?.wordCount == count
                        while (!committed() && SystemClock.elapsedRealtime() < until) SystemClock.sleep(100)
                        assertEquals(modified, BookHelp.getContent(saved, chapter))
                        assertEquals(count, appDb.bookChapterDao.getChapter(url, 0)?.wordCount)
                    } finally {
                        BookHelp.saveText(saved, chapter, text)
                        assertEquals(com.farfarfun.funread.utils.StringUtils.wordCountFormat(text.length),
                            appDb.bookChapterDao.getChapter(url, 0)?.wordCount)
                    }
                }
            }
        }
    }
}

private fun AccessibilityNodeInfo.replaceText(updated: String) {
    check(performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
        putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, updated)
    }))
}

internal fun changeField(value: String, updated: String) {
    focusField(value).replaceText(updated)
    expectVisible(updated)
}

internal fun changeFieldAndWait(value: String, updated: String) {
    val ui = InstrumentationRegistry.getInstrumentation().uiAutomation
    focusField(value)
    ui.waitForIdle(300, 5000)
    if (android.os.Build.VERSION.SDK_INT >= 33) ui.clearCache()
    val input = focusField(value)
    val previous = input.text?.toString().orEmpty()
    input.replaceText(updated)
    // A row may already contain the query. Re-read this editor across frames,
    // including after the keyboard has delivered its initial editing state.
    val started = SystemClock.elapsedRealtime()
    var stableSince = 0L
    var resent = false
    var actual: String? = null
    while (SystemClock.elapsedRealtime() - started < 10000) {
        if (android.os.Build.VERSION.SDK_INT >= 33) ui.clearCache()
        val current = field("", focused = true)?.takeIf { it.windowId == input.windowId }
        val now = SystemClock.elapsedRealtime()
        actual = current?.let { it.text?.toString().orEmpty() }
        if (actual == updated) {
            if (stableSince == 0L) stableSince = now
            if (now - stableSince >= 300) return
        } else {
            stableSince = 0L
            if (!resent && now - started >= 1200 && actual == previous && current != null && current == input) {
                current.replaceText(updated)
                resent = true
            }
        }
        SystemClock.sleep(80)
    }
    error("Expected focused editor '$updated', last value '$actual', repeated input=$resent")
}

internal fun field(value: String, focused: Boolean = false): AccessibilityNodeInfo? {
    fun find(node: AccessibilityNodeInfo, value: String): AccessibilityNodeInfo? {
        if (node.isEditable && (!focused || node.isFocused) && node.text?.toString().orEmpty().contains(value)) return node
        for (i in 0 until node.childCount) {
            val child = node.getChild(i) ?: continue
            find(child, value)?.let { return it }
        }
        return null
    }
    return InstrumentationRegistry.getInstrumentation().uiAutomation.rootInActiveWindow?.let { find(it, value) }
}

internal fun focusField(value: String): AccessibilityNodeInfo {
    val input = checkNotNull(field(value))
    fun writable(node: AccessibilityNodeInfo) = node.isFocused &&
        node.actionList.any { it.id == AccessibilityNodeInfo.ACTION_SET_TEXT }
    if (writable(input)) return input
    check(input.performAction(AccessibilityNodeInfo.ACTION_CLICK))
    val deadline = SystemClock.elapsedRealtime() + 5000
    while (SystemClock.elapsedRealtime() < deadline) {
        field(value)?.let { node ->
            if (node.refresh() && writable(node)) return node
        }
        SystemClock.sleep(50)
    }
    val node = field(value)
    error("Text field not writable, focus=${node?.isFocused}, actions=${node?.actionList}")
}
