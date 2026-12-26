package com.farfarfun.funread.model

internal object NativeCore {
    init {
        System.loadLibrary("funread_core")
    }

    const val FORM = 0
    const val HEX = 1
    const val FORM_FIELDS = 3
    const val FORM_FIELDS_UTF8 = 4
    const val SOURCE_QUERY = 5
    const val BASE64_ENCODE = 16
    const val BASE64_DECODE = 32

    external fun redirectTag(location: CharArray): CharArray?
    external fun releaseIndex(assets: Array<String>, supported: Array<String>): Int
    external fun releaseVersion(remote: CharArray, local: CharArray, offer: Boolean): Int
    external fun releaseName(tag: CharArray, name: CharArray): CharArray?
    external fun releaseAbi(name: CharArray): String?
    external fun preferredAbi(supported: Array<String>): String?
    external fun officialReleaseOrder(variants: Array<String>, times: LongArray): IntArray?
    external fun exportStyle(selected: CharArray, shared: CharArray): ByteArray?
    external fun styleAssets(json: CharArray, root: CharArray, hasFont: Boolean): ByteArray?
    external fun themeBackgroundAllowed(argb: Int, night: Boolean): Boolean
    external fun colorLight(argb: Int): Boolean
    external fun sourceScriptEnd(input: CharArray, ignoreCase: Boolean): Int
    external fun inlineVariable(length: Int): Boolean
    external fun variableComment(comment: CharArray, hint: CharArray): CharArray?
    external fun sourceComment(previous: CharArray, error: CharArray?): CharArray?
    external fun readerExit(shelved: Boolean, ask: Boolean, event: Int): Int
    external fun readerMode(kind: Int, manga: Boolean): Int
    external fun refreshType(current: Int, success: Boolean): Int
    external fun updateType(current: Int, enabled: Boolean): Int
    external fun bookTarget(
        action: Int, previous: String?, url: String, occupied: Boolean, owner: String?, temporary: Boolean
    ): Int
    external fun directoryWrite(
        oldType: Int, oldTime: Long, type: Int, time: Long, same: Boolean,
        countIfLoading: Int, background: Boolean, enabled: Boolean
    ): Int
    external fun refreshAllowed(type: Int, enabled: Boolean, local: Boolean): Boolean
    external fun detailType(current: Int, action: Int): Int
    external fun wordCount(words: Int, raw: String?, scaled: DoubleArray): String?
    external fun assignGroups(current: Long, chosen: Long, append: Boolean): Long
    external fun batchSourceDelay(local: Boolean, sameSource: Boolean, seconds: Int): Long
    external fun sourceChoice(current: Int, next: Int, sameUrl: Boolean): Int
    external fun sourceType(kind: Int): Int
    external fun searchResultIndex(requested: Int, count: Int): Int
    external fun coverCandidate(fields: Array<String>): Boolean
    external fun searchPositions(text: CharArray, query: CharArray, occurrence: Int, pages: IntArray): IntArray?
    external fun scopeNames(input: CharArray): IntArray?
    external fun restoredType(kind: Int, local: Boolean): Int
    external fun editedType(current: Int, local: Boolean, selection: Int): Int
    external fun readCache(root: String, key: String, limit: Long): ByteArray?
    external fun writeCache(root: String, key: String, data: ByteArray?, seconds: Int, size: Long, count: Int): Boolean
    external fun checkWrite(path: CharArray): Boolean
    external fun deletePath(path: CharArray, root: Boolean): Boolean
    external fun clearAppDataDirs(web: Boolean, first: String, second: String): Boolean
    external fun shareQr(text: String, highCorrection: Boolean): IntArray?
    external fun scanArchive(
        fd: Int, root: String?, select: java.util.function.Predicate<String>, check: Runnable?
    )
    external fun archiveContent(bytes: ByteArray, name: String, check: Runnable): ByteArray?
    external fun packFiles(output: String, paths: Array<String>?)
    external fun packBytes(name: String, data: ByteArray): ByteArray?
    external fun unpackFiles(input: String, root: String, backup: Boolean, check: Runnable?)
    external fun backupPlan(groups: Array<String>): ByteArray?
    external fun importRoute(path: String, host: String): String?
    external fun editorInput(kind: Int, text: CharArray): Int
    external fun importKind(keys: Array<String>): String?
    external fun pickerActions(mode: Int): IntArray?
    external fun pickerTypes(extensions: Array<String>): ByteArray?
    external fun importName(name: CharArray): Boolean
    external fun importFileKind(name: CharArray, extraBreaks: Boolean, foldI: Boolean): Int
    external fun shareHasLink(text: CharArray, unicodeSpaces: Boolean): Boolean
    external fun appendImportGroup(old: CharArray, group: CharArray): CharArray?
    external fun historyAction(value: CharArray, known: Boolean, remove: Boolean): Int
    external fun unusedGroup(used: Long): Long
    external fun selectGroup(mask: Long, id: Long, checked: Boolean): Long
    external fun lanStart(port: Int, socket: Boolean, cache: String, callback: Any): Int
    external fun lanStop(port: Int)
    external fun lanReply(id: Long, code: Int, bytes: ByteArray?): Boolean
    external fun lanOrigin(origin: String?, host: String?): Boolean
    external fun webHostAllowed(origin: ByteArray, request: ByteArray, numericOnly: Boolean): Boolean
    external fun webEndpoint(method: ByteArray, path: ByteArray): String?
    external fun webServiceCommand(action: ByteArray, running: Boolean): Int
    external fun webDebugFrame(state: Int): Int
    external fun writeProgress(
        name: CharArray, author: CharArray, index: Int, position: Int, time: Long,
        title: CharArray?, sorted: Boolean
    ): ByteArray?
    external fun readProgress(input: CharArray): com.farfarfun.funread.data.entities.BookProgress?
    external fun progressMatches(name: String, author: String, currentName: String, currentAuthor: String): Boolean
    external fun progressWrite(previous: Int, index: Int, pos: Int, refresh: Boolean): Int
    external fun progressCurrent(
        savedIndex: Int, savedPos: Int, snapshotIndex: Int, snapshotPos: Int,
        readerIndex: Int, readerPos: Int, initialIndex: Int, initialPos: Int
    ): Boolean
    external fun rssHtml(content: CharArray, style: CharArray): CharArray?
    external fun sourceFields(name: CharArray, url: CharArray, batch: Boolean): Boolean
    external fun assetPath(path: CharArray): CharArray?
    external fun assetMime(extension: ByteArray): String?
    external fun chinese(text: CharArray, traditional: Boolean, load: () -> ByteArray): CharArray?
    external fun clearChinese()
    external fun decodeHex(input: CharArray): ByteArray?
    external fun convert(input: ByteArray, mode: Int): ByteArray?
    external fun escape(input: CharArray): ByteArray?
    external fun escapeFields(input: CharArray): ByteArray?
    external fun formRanges(input: CharArray): IntArray?
    external fun fontFiles(names: Array<CharArray>, localStart: Int): IntArray?
    external fun detectCharset(bytes: ByteArray): String
    external fun fontTables(bytes: ByteArray): Array<Any>?
    external fun fontMap(table: ByteArray): IntArray?
    external fun webTarget(scheme: ByteArray, page: Int): Int
    external fun usePageTitle(title: CharArray, url: CharArray, current: CharArray, rss: Boolean): Boolean
    external fun webBack(custom: Boolean, canGoBack: Boolean, history: Int, fullscreen: Boolean): Int
    external fun webViewString(json: CharArray, trimQuotes: Boolean): CharArray?
    external fun replaceFont(codePairs: IntArray, filter: Boolean): CharArray?
    external fun listPrefix(rule: CharArray, rss: Boolean): Int
    external fun sourcePage(count: Int, first: Boolean, seen: Boolean, nextChapter: Boolean): Int
    external fun sourceLines(text: CharArray, indent: Boolean): CharArray?
    external fun sourceWait(key: String, rate: CharArray?, now: Long): Int
    external fun queryFields(input: CharArray): Array<String>?
    external fun isEncoded(input: CharArray, query: Boolean): Boolean
    external fun linkKind(input: CharArray, extraBreaks: Boolean): Int
    external fun dataPayload(input: CharArray, extraBreaks: Boolean): IntArray?
    external fun requestKind(post: Boolean, form: Boolean, blank: Boolean, explicit: Boolean, web: Boolean): Int
    external fun baseUrlEnd(input: CharArray): Int
    external fun bodyKind(input: CharArray): Int
    external fun ruleData(input: CharArray, upload: Boolean): Any?
    external fun ruleFields(input: CharArray): Array<String?>?
    external fun requestOptions(input: CharArray): Array<Any?>?
    external fun urlOptions(input: CharArray, unicode: Boolean): IntArray?
    external fun cookieRanges(input: CharArray): IntArray?

    external fun rulePrefix(input: CharArray, json: Boolean): Int
    external fun innerRules(rule: CharArray, json: Boolean, resolve: (CharArray) -> CharArray): CharArray?
    external fun putRanges(input: CharArray): IntArray?
    external fun replacementFields(input: CharArray): IntArray?
    external fun ruleParams(input: CharArray, unicodeDigits: Boolean): IntArray?
    external fun pageUrl(input: CharArray, page: Int, extraBreaks: Boolean): CharArray?
    external fun selectorSpecs(rule: CharArray): IntArray?
    external fun selectorText(values: Array<CharArray>): CharArray?
    external fun selectorAttributes(values: Array<CharArray>): IntArray?
    external fun selectorIndexes(size: Int, specs: IntArray): IntArray?
    external fun interleave(lengths: IntArray): IntArray?
    external fun completeRule(rule: CharArray, previous: CharArray, kind: Int, imageClasses: CharArray): String?
    external fun debugTarget(input: CharArray): Int
    external fun rssDebugStep(empty: Boolean, articles: Boolean, description: Boolean, content: Boolean): Int
    external fun moveOrders(
        orders: IntArray, from: Int, to: Int, sourceDirection: Int = 0, books: Boolean = false
    ): IntArray?
    external fun finishPage(
        data: IntArray, start: Int, length: Int, number: Int, step: Float,
        height: Int, bottom: Int, justify: Boolean
    ): Boolean
    external fun tipLayout(layout: IntArray, hideStatusBar: Boolean): Boolean
    external fun tipSlots(current: IntArray, index: Int, value: Int): IntArray?
    external fun paperColor(samples: IntArray): Int
    external fun artwork(width: Int, height: Int, targetWidth: Int, targetHeight: Int, fit: Boolean): IntArray?
    external fun svgSize(data: ByteArray?, path: String?): IntArray?
    external fun svgBitmap(data: ByteArray?, path: String?, width: Int, height: Int): android.graphics.Bitmap?
    external fun filterBitmap(input: android.graphics.Bitmap, output: android.graphics.Bitmap, radius: Int): Boolean
    external fun imageSample(width: Int, height: Int, targetWidth: Int, targetHeight: Int): Int
    external fun thumbnailSample(width: Int, height: Int, side: Int, pixels: Int): Int
    external fun imageCacheMb(value: Int): Int
    external fun imageCapacity(limit: Int, used: Int, items: Int, incoming: Int): Int
    external fun imageFrame(
        width: Int, height: Int, column: Int, page: Int, y: Float,
        full: Boolean, single: Boolean, asynchronous: Boolean, scroll: Boolean
    ): FloatArray?
    external fun keepAwake(seconds: Int, systemMs: Int, autoPage: Boolean): Long
    external fun selectionAnchor(expanded: Boolean, top: Int, bottom: Int, end: Int): Int
    external fun readerBrightness(visible: Boolean, automatic: Boolean, value: Int): Float
    // previous, next, maximum, position, release (0 ignore, 1 page, 2 confirm, 3 chapter).
    external fun readerSeek(mode: String, chapter: Int, chapters: Int, page: Int, pages: Int,
        confirmed: Boolean): IntArray?
    external fun readerToolbar(local: Boolean, txt: Boolean, epub: Boolean, shelf: Boolean,
        dav: Boolean, addition: Boolean): Int
    external fun readerSourceActions(login: Boolean, vip: Boolean, paid: Boolean): Int
    external fun sliderLimits(panel: String): IntArray?
    external fun numberBounds(key: String): IntArray?
    external fun webServicePort(port: Int): Int
    external fun readerSettingChange(key: String): String?
    external fun doublePage(mode: Int, wide: Boolean, tablet: Boolean, animation: Int, current: Boolean): Boolean
    external fun pageBounds(
        width: Int, height: Int, double: Boolean, padding: IntArray, horizontal: Int, vertical: Int
    ): IntArray?
    // 0 stays put, 1 turns a page, 2 changes chapter. Missing chapter has -1 pages.
    external fun pagePreview(relative: Int, index: Int, pages: Int, complete: Boolean): Int
    external fun pageAvailable(relative: Int, index: Int, pages: Int, complete: Boolean, neighbor: Boolean): Boolean
    external fun pageTurn(
        forward: Boolean, index: Int, pages: Int, complete: Boolean, hasNeighbor: Boolean,
        loaded: Boolean, neighborComplete: Boolean, scroll: Boolean
    ): Int
    external fun horizontalDrag(
        sx: Float, sy: Float, x: Float, y: Float, pointers: Int, threshold: Int, direction: Int, last: Float
    ): Int
    external fun curlCorner(width: Int, height: Int, x: Float, y: Float, direction: Int): Int
    external fun curlTouchY(height: Int, start: Float, y: Float, direction: Int): Float
    external fun readerTouch(previous: Int, event: Int, dx: Float, dy: Float, slop: Int, selected: Boolean, dragged: Boolean): Int
    external fun pageDrag(deltaX: Float, deltaY: Float, slopSquared: Int): Boolean
    external fun scrollStep(offset: Int, height: Float, viewport: Int, prev: Boolean, next: Boolean, output: IntArray): Boolean
    external fun readerFling(y: Int, velocity: Int, height: Int, density: Float, friction: Float): IntArray?
    external fun turnDuration(speed: Int, width: Int, height: Int, dx: Int, dy: Int): Int
    external fun scrollOffset(forward: Boolean, fullPage: Boolean, height: Int, top: Int, lineEdge: Float): Int
    external fun turnDelta(
        width: Int, height: Int, start: Float, x: Float, y: Float,
        next: Boolean, cancel: Boolean, simulation: Boolean, right: Boolean, bottom: Boolean
    ): IntArray?
    external fun lineStyle(
        optimize: Boolean, overflow: Boolean, textOnly: Boolean, message: Boolean, spacing: Boolean,
        reading: Boolean, hits: Int, ink: Boolean, normal: Boolean, image: Boolean
    ): Int
    external fun scriptParts(input: CharArray, foldLongS: Boolean, url: Boolean, skipColon: Boolean): IntArray?
    external fun exploreRanges(input: CharArray, rss: Boolean = false): IntArray?
    external fun offsets(input: CharArray, mode: Int, code: Boolean): IntArray?
    // Triples of UTF-16 offsets: match, preview start and exclusive preview end.
    external fun findInChapter(text: CharArray, query: CharArray): IntArray?
    external fun paragraphSpans(lines: IntArray, split: Boolean): IntArray?
    external fun paragraphNumber(ranges: IntArray, position: Int): Int
    external fun replaceLiteral(
        text: CharArray, pattern: CharArray, replacement: CharArray, extractFirst: Boolean = false
    ): CharArray?
    external fun stripCredit(text: CharArray, author: Boolean, unicode: Boolean, extraBreaks: Boolean): CharArray?
    external fun ruleFlag(text: CharArray, nullIsTrue: Boolean, foldLongS: Boolean): Boolean
    external fun unescapeHtml4(input: CharArray): CharArray?
    external fun formatHtml(
        text: CharArray, keepImages: Boolean, unicode: Boolean, unicodeDigits: Boolean
    ): CharArray?
    external fun reflow(
        source: CharArray, title: CharArray, unicode: Boolean, random: java.util.Random?
    ): CharArray?
    external fun mergeDialogue(text: CharArray, quotes: IntArray, modes: IntArray, breaks: IntArray): CharArray?
    external fun splitCandidates(text: CharArray, minimum: Int, trigger: Int): IntArray?
    external fun reduceDialogue(text: CharArray): CharArray?
    external fun reverseChapterText(text: CharArray): CharArray?
    external fun contentRanges(text: CharArray, beforeRules: Boolean): IntArray?
    external fun pageKeyAction(
        code: Int, prev: Boolean, next: Boolean, volume: Boolean, release: Boolean, repeat: Boolean,
        immediate: Boolean, playing: Boolean, duringPlayback: Boolean, manga: Boolean
    ): Int
    external fun pageKey(keys: ByteArray, code: Int): Boolean
    external fun tapAction(x: Float, y: Float, width: Int, height: Int, interrupted: Boolean,
        actions: IntArray, playing: Boolean): Int
    external fun aloudText(pages: Array<CharArray>, split: Boolean, start: Int): CharArray?
    external fun speechRanges(text: CharArray, limit: Int): IntArray?
    external fun silentParagraph(types: ByteArray): Boolean
    external fun speechMove(
        queue: IntArray, mode: Int, index: Int, position: Int, offset: Int, page: Int, next: Int
    ): IntArray?
    external fun speechStart(
        page: Int, start: Int, split: Boolean, last: Boolean, lastPosition: Int, count: Int,
        lengths: IntArray, ranges: IntArray, whole: IntArray
    ): IntArray?
    external fun speechOffset(lengths: IntArray, position: Int): Int
    external fun mediaKey(action: Int, code: Int, chapters: Boolean): Int
    external fun speechControl(running: Boolean, paused: Boolean, scroll: Boolean, moved: Boolean): Int
    external fun playbackKey(action: Int, key: Int, repeat: Int, chapters: Boolean, audio: Boolean): Int
    external fun audioSeek(position: Long, duration: Int, fallback: Int): Int
    external fun playbackMinutes(value: Int): Int
    external fun playbackRate(current: Float, delta: Float): Float
    external fun mediaButton(
        speech: Int, audio: Int, key: Boolean, enabled: Boolean, reader: Boolean, afterExit: Boolean, active: Boolean
    ): Int
    external fun focusAction(change: Int, paused: Boolean, resume: Boolean, ignore: Boolean): Int
    external fun speechFailure(failures: Int, playback: Boolean, network: Boolean, next: Boolean): Int
    external fun speechCrossing(position: Int, offset: Int, nextPage: Int): Int
    external fun speechElapsed(length: Int, elapsed: Long, duration: Long): Int
    external fun speechStep(position: Int, length: Int, offset: Int, forward: Boolean): Int
    external fun changeSpeechOnCall(state: Int, paused: Boolean, pending: Boolean): Boolean
    external fun timerMinutes(minutes: Int, add: Boolean, paused: Boolean): Int
    external fun audioStart(
        resume: Boolean, restart: Boolean, fresh: Boolean, occupied: Boolean,
        loading: Boolean, valid: Boolean, playing: Boolean
    ): Int
    external fun playbackEvent(state: Int, play: Boolean): Int
    external fun audioAction(status: Int, ready: Boolean, navigation: Int): Int
    external fun nextAudioMode(mode: Int): Int
    external fun audioMillis(value: Long, fallback: Int): Int
    external fun audioNavigation(index: Int, total: Int, position: Int, duration: Int): Int
    external fun nextAudio(mode: Int, current: Int, count: Int, draw: Int): Int
    external fun aloudSpan(lines: IntArray, position: Int): IntArray?
    external fun columnPosition(parts: IntArray): Int
    external fun visibleLines(lines: FloatArray, offset: Float, start: Int, end: Int): ByteArray?
    external fun hitLine(bounds: FloatArray, x: Float, y: Float, offset: Float, drag: Boolean, half: Int): Int
    external fun hitColumn(bounds: FloatArray, x: Float, drag: Boolean): Int
    external fun wordSelection(columns: IntArray, ends: IntArray, row: Int, column: Int): IntArray?
    external fun selectedText(layout: IntArray, text: CharArray): CharArray?
    external fun selectionActions(pageAndLines: IntArray): ByteArray?
    external fun autoPageState(state: Int, event: Int): Int
    external fun autoPageStep(
        state: DoubleArray, height: Int, seconds: Int, elapsed: Long, scroll: Boolean
    ): Boolean
    external fun palmDoc(input: ByteArray, size: Int): ByteArray?
    external fun mobiHuffDictionary(records: Array<ByteArray>): ByteArray?
    external fun mobiHuff(input: ByteArray, dictionary: java.nio.ByteBuffer, size: Int): ByteArray?
    external fun pdbOffsets(table: ByteArray): IntArray?
    external fun mobiHeader(data: ByteArray): IntArray?
    external fun mobiCncx(data: ByteArray): IntArray?
    external fun mobiIndexHeader(input: ByteArray): IntArray?
    external fun mobiIndex(data: ByteArray, tags: ByteArray, controls: Int): IntArray?
    external fun kf8Section(data: ByteArray, size: Int, parts: IntArray): ByteArray?
    external fun mobiExth(data: ByteArray, start: Int): IntArray?
    external fun mobiPageBreaks(data: ByteArray, base: Int, state: Int, start: Int, unicode: Boolean): IntArray?
    external fun mobiContentEnd(input: ByteArray, flags: Int): Int
    external fun textChapterEnds(input: ByteArray, length: Int): IntArray?
    external fun textHeadingPlan(points: LongArray, end: Long, characters: Long, split: Boolean): LongArray?
    external fun textRuleHits(input: IntArray, used: Int, last: Int): IntArray?
    external fun pdfPages(count: Int, chapter: Int, size: Int): IntArray?
    external fun openDocument(fd: Int, format: String, unicodeSpaces: Boolean): Long
    external fun documentBytes(id: Long, name: String): ByteArray?
    external fun publishFile(path: CharArray, input: java.io.InputStream, check: Runnable? = null)
    external fun openResponse(input: java.io.InputStream, coding: String): Long
    external fun readResponse(id: Long, length: Int): ByteArray?
    external fun closeDocument(id: Long, metadata: ByteArray?): Boolean
    external fun createEpub(path: String): Long
    external fun writeEpub(id: Long, name: String, data: ByteArray?, file: String?, title: String?, volume: Boolean): Boolean
    external fun epubResources(count: Int, start: Int, next: Int, fragment: Boolean): IntArray?
    external fun validUmdDirectory(offsets: IntArray, count: Int, size: Int, end: Int): Boolean
    external fun documentLinks(ids: IntArray, mobi: Boolean): IntArray?
    external fun umdText(bytes: ByteArray, start: Int, end: Int, body: Boolean): CharArray?
    external fun textBody(text: CharArray, title: CharArray, unicode: Boolean): CharArray?
    external fun titleEnd(text: CharArray, book: CharArray, title: CharArray, flexible: Boolean, unicode: Boolean): Int
    external fun fileCredits(stem: CharArray, extraBreaks: Boolean): IntArray?
    external fun prefetchBounds(current: Int, count: Int, ahead: Int, forward: Boolean): IntArray
    external fun readerDirectory(local: Boolean, changed: Boolean, count: Int, source: Boolean): Int
    external fun readerSyncMode(shelved: Boolean, jump: Boolean, speaking: Boolean, plus: Boolean): Int
    external fun readerRefreshDue(index: Int, count: Int, checked: Long, now: Long): Boolean
    external fun prefetchAction(index: Int, count: Int, downloaded: Boolean, failures: Int): Int
    external fun pageLookup(starts: IntArray, pos: Int, direction: Int, lastEnd: Int): Int
    external fun readingLabel(chapter: Int, total: Int, page: Int, count: Int, formatted: String): String
    external fun measureParagraph(
        text: CharArray, widths: FloatArray, ends: IntArray?, chinese: Float,
        origin: Int, width: Int, window: Int, padding: Int, double: Boolean, lines: Int, left: Int,
        indent: Int, indentWidth: Float, font: Float, paddingTop: Int, descent: Float,
        height: Float, spacing: Float, gap: Int, visible: Int, y: Float, titleTop: Int,
        firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean, volume: Boolean,
        empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
    ): IntArray?
    external fun messageLine(
        text: CharArray, widths: FloatArray, origin: Int, width: Int, font: Float
    ): IntArray?
    external fun pageBreak(
        requested: Float, visible: Int, double: Boolean, origin: Int, width: Int,
        padding: Int, lines: Int, left: Int
    ): IntArray?
    external fun pageTips(chapter: Int, total: Int, page: Int, count: Int, complete: Boolean, progress: String): Array<String>
    external fun readingRatio(chapter: Int, total: Int, page: Int, count: Int): Double
    external fun photoScroll(start: Float, end: Float, extent: Float, delta: Float): Boolean
    external fun photoRotation(degrees: Float): Float
    external fun photoOffset(start: Float, end: Float, extent: Float): Int
    external fun photoResistance(overScroll: Float, delta: Float, limit: Int): Float
    external fun mangaFooter(
        hidden: BooleanArray, name: CharArray, pageLabel: CharArray, chapterLabel: CharArray,
        ratioLabel: CharArray, ratio: CharArray, page: Int, pages: Int, chapter: Int, chapters: Int
    ): CharArray?
    external fun mangaInk(pixels: IntArray, threshold: Int): Boolean
    external fun chapterTitles(
        title: CharArray, hidden: Boolean, volume: Boolean, empty: Boolean, review: Boolean
    ): Array<String>?
    external fun inlineParagraph(text: CharArray): Array<String>
    external fun bodyParts(text: CharArray, single: Boolean, pending: Boolean): IntArray?
    external fun imageRanges(text: CharArray): IntArray?
    external fun mangaMatrix(red: Int, green: Int, blue: Int, alpha: Int): FloatArray?
    external fun mangaToggle(flags: Int, option: Int): Int
    external fun mangaMotion(
        mode: Int, visible: Boolean, menu: Boolean, loading: Boolean, horizontal: Boolean,
        noAnimation: Boolean, noSnap: Boolean, speed: Int
    ): IntArray?
    external fun mangaRows(sources: Array<CharArray>, volume: Boolean, hidden: Boolean): IntArray?
    external fun mangaPreload(position: Int, previous: Int, count: Int, limit: Int): IntArray?
    external fun mangaDownload(bytes: Long, total: Long, complete: Boolean): Int
    external fun mangaPan(scale: Float, half: Int, initialHalf: Int, offset: Float): Float
    external fun mangaTap(x: Float, y: Float, width: Int, height: Int, disabled: Boolean): Int
    external fun mangaFilter(ink: Boolean, gray: Boolean, threshold: Int): Int
    external fun mangaLoad(current: Int, index: Int, volume: Boolean, length: Int, images: Int): Int
    external fun mangaPosition(previous: Int, index: Int, count: Int, hideTitle: Boolean): IntArray?
    external fun progressTarget(remoteIndex: Int, remotePos: Int, index: Int, pos: Int, chapters: Int): Int
    external fun progressAction(mode: Int, present: Boolean, remoteIndex: Int, remotePos: Int,
        index: Int, pos: Int, chapters: Int): Int
    external fun normalizeFileName(name: CharArray): CharArray?
    external fun exportFileName(name: CharArray, author: CharArray?, volume: Int, suffix: CharArray): CharArray?
    external fun cachePrefix(title: CharArray): CharArray?
    external fun downloadType(raw: CharArray): CharArray?
    external fun downloadName(raw: CharArray): Boolean
    external fun downloadState(status: Int, received: Long, total: Long, cancel: Boolean): IntArray?
    external fun urlSuffix(url: CharArray): CharArray?
    const val RECORD_PAGE = 0
    const val BOOKMARK_SECTIONS = 1
    const val BOOKMARK_MARKDOWN = 2
    const val FAVORITE_GROUPS = 3
    const val FAVORITE_EDIT = 4
    const val BOOK_MARKDOWN = 5
    const val RELEASE_ASSETS = 6
    const val KEYBOARD_EDIT = 8
    const val SOURCE_DRAFT = 10
    external fun openStore(path: String, defaults: Boolean, locale: String, collator: android.icu.text.Collator): Long
    external fun store(handle: Long, action: String, key: String, input: ByteArray): ByteArray
    const val DAV_LIST = 12
    external fun appJson(operation: Int, rows: ByteArray): ByteArray?
    external fun webDavRoot(url: CharArray, directory: CharArray): CharArray?
    external fun progressFileName(name: CharArray, author: CharArray): CharArray?
    // -1 means no matching backup, -2 indicates invalid input.
    external fun latestBackup(names: Array<CharArray>, modified: LongArray): Int
    external fun progressDownloads(
        names: Array<CharArray>, modified: LongArray, books: Array<CharArray>,
        authors: Array<CharArray>, synced: LongArray
    ): IntArray?
    external fun uniqueUrls(urls: Array<String>, fromEnd: Boolean, reverse: Boolean): IntArray?
    external fun cacheGaps(start: Int, end: Int, running: IntArray): IntArray?
    external fun chapterOptions(simulation: Boolean, start: Int, value: Int, total: Int): IntArray?
    external fun cacheEnd(end: Int, last: Int): Int
    external fun cacheRetry(stopped: Boolean, cancelled: Boolean, failures: Int): Boolean
    external fun tocPositions(current: Int, indices: IntArray): IntArray?
    external fun cachedChapters(files: Array<String>, names: Array<String>, volumes: ByteArray): IntArray?
    external fun volumePlaceholder(url: CharArray, title: CharArray): Boolean
    external fun exportScope(input: ByteArray): Boolean
    // Row zero identifies reversed input ranges for logging. Remaining rows are chapter indices per volume.
    external fun exportPlan(input: ByteArray, count: Int, size: Int): Array<IntArray>?
    external fun exportImages(text: CharArray): IntArray?
    external fun exportProgress(chapters: Int, selected: Int, completed: Int, count: Int, total: Int, written: Int): Int
    external fun epubHtml(model: CharArray, fields: Array<CharArray>, unicode: Boolean): ByteArray?
    external fun mergeSearch(
        query: String, precision: Boolean, previous: Int, rows: Array<Array<String>>
    ): IntArray?
    external fun checkGroups(stage: Int, search: Boolean, passed: Boolean): String?
    external fun validationDepth(info: Boolean, toc: Boolean, content: Boolean, sourceType: Int): Int
    external fun checkTime(elapsed: Long, timeout: Long, passed: Boolean): Long
    external fun invalidGroups(names: CharArray): CharArray?
    external fun mainSourceFilter(discovery: Boolean, query: CharArray): Int
    external fun rssTarget(value: CharArray, rule: Boolean): IntArray?
    external fun sourceFilter(list: Int, shortcut: Int, query: CharArray): Int
    external fun ruleWrite(editing: Boolean, exists: Boolean, sameKey: Boolean, occupied: Boolean): Int
    external fun editGroups(current: CharArray, remove: CharArray, add: CharArray): CharArray?
    external fun groupRanges(text: CharArray): IntArray?
    external fun candidateCache(used: Int, previous: Int, incoming: Int): Int
    external fun candidateDepth(info: Boolean, toc: Boolean, words: Boolean): Int
    external fun candidateChapter(text: CharArray): Int
    external fun edgeOrders(values: IntArray, edge: Int, top: Boolean, mode: Int): IntArray?
    external fun sourceDragDirection(mode: Int, ascending: Boolean, byDomain: Boolean): Int
    external fun filteredTieOrders(orders: IntArray, from: Int, to: Int): IntArray?
    external fun renumberOrders(overrides: IntArray): IntArray?
    external fun candidateOrder(rows: IntArray, details: Boolean): IntArray?
    external fun sourceScore(total: Int, previous: Int, score: Int): Int
    external fun sourceOrder(mode: Int, ascending: Boolean, values: LongArray, keys: Array<ByteArray>?): IntArray?
    external fun mainPages(discovery: Boolean, rss: Boolean, home: String): IntArray?
    external fun shelfSettings(current: IntArray, draft: IntArray): IntArray?
    external fun bookUrls(input: CharArray): IntArray?
    external fun shelfInput(input: CharArray): Int
    external fun shelfFilter(query: String, fields: Array<String>): IntArray?
    external fun shelfOrder(mode: Int, values: LongArray?, keys: Array<ByteArray>?): IntArray?
    external fun fileOrder(
        metadata: LongArray, names: Array<CharArray>?, descending: Boolean, nameOrder: Int, query: CharArray
    ): IntArray?
    external fun visibleChapters(
        total: Int, first: Int, daily: Int, startYear: Int, startMonth: Int, startDay: Int,
        year: Int, month: Int, day: Int
    ): Int
    external fun unreadChapters(total: Int, current: Int): Int
    // Normalize once, store the chapter number alongside the returned name.
    external fun chapterTitle(
        text: CharArray, numbers: IntArray, index: Int,
        unicodeSpaces: Boolean, unicodeDigits: Boolean, unicodeWords: Boolean
    ): CharArray?
    external fun scriptChapter(text: CharArray, unicodeSpaces: Boolean, extraBreaks: Boolean): String?
    external fun layoutUpdate(offset: Int, index: Int, start: Int, length: Int, position: Int,
        available: Boolean, scrollPage: Int): Int
    external fun chapterStep(current: Int, total: Int, forward: Boolean, position: Int,
        loaded: Boolean, update: Boolean, inPlace: Boolean): IntArray?
    external fun chapterWindow(current: Int, oldSize: Int, newSize: Int): IntArray?
    external fun matchChapter(
        titles: Array<CharArray>, numbers: IntArray, start: Int, fallback: Int
    ): Int
}
