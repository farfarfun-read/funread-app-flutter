package com.farfarfun.funread.data.dao

import org.json.JSONArray
import com.farfarfun.funread.data.entities.*

private val bookConfig = Book.Converters()
private val sourceRule = BookSource.Converters()

internal class Row(names: JSONArray) {
    private val columns = (0 until names.length()).associateBy { names.getString(it).lowercase() }
    private lateinit var cursor: JSONArray

    fun <T> decode(values: JSONArray, read: Row.() -> T): T {
        cursor = values
        return read()
    }

    private fun index(name: String) = columns.getValue(name.lowercase())
    private fun string(name: String) = index(name).let { if (cursor.isNull(it)) null else cursor.getString(it) }
    private fun int(name: String) = cursor.getInt(index(name))
    private fun long(name: String) = cursor.getLong(index(name))
    private fun boolean(name: String) = int(name) != 0
    private fun optionalBoolean(name: String) = if (cursor.isNull(index(name))) null else boolean(name)
    private fun optionalLong(name: String) = if (cursor.isNull(index(name))) null else long(name)
    fun text(): String = cursor.getString(0)

    fun readBook() = Book(
        bookUrl = checkNotNull(string("bookUrl")),
        tocUrl = checkNotNull(string("tocUrl")),
        origin = checkNotNull(string("origin")),
        originName = checkNotNull(string("originName")),
        name = checkNotNull(string("name")),
        author = checkNotNull(string("author")),
        kind = string("kind"),
        customTag = string("customTag"),
        coverUrl = string("coverUrl"),
        customCoverUrl = string("customCoverUrl"),
        intro = string("intro"),
        customIntro = string("customIntro"),
        charset = string("charset"),
        type = int("type"),
        group = long("group"),
        latestChapterTitle = string("latestChapterTitle"),
        latestChapterTime = long("latestChapterTime"),
        lastCheckTime = long("lastCheckTime"),
        lastCheckCount = int("lastCheckCount"),
        totalChapterNum = int("totalChapterNum"),
        durChapterTitle = string("durChapterTitle"),
        durChapterIndex = int("durChapterIndex"),
        durChapterPos = int("durChapterPos"),
        durChapterTime = long("durChapterTime"),
        wordCount = string("wordCount"),
        canUpdate = boolean("canUpdate"),
        order = int("order"),
        originOrder = int("originOrder"),
        variable = string("variable"),
        readConfig = bookConfig.stringToReadConfig(string("readConfig")),
        syncTime = long("syncTime"),
    )

    fun readBookGroup() = BookGroup(
        groupId = long("groupId"),
        groupName = checkNotNull(string("groupName")),
        cover = string("cover"),
        order = int("order"),
        enableRefresh = boolean("enableRefresh"),
        show = boolean("show"),
        bookSort = int("bookSort"),
    )

    fun readBookSource() = BookSource(
        bookSourceUrl = checkNotNull(string("bookSourceUrl")),
        bookSourceName = checkNotNull(string("bookSourceName")),
        bookSourceGroup = string("bookSourceGroup"),
        bookSourceType = int("bookSourceType"),
        bookUrlPattern = string("bookUrlPattern"),
        customOrder = int("customOrder"),
        enabled = boolean("enabled"),
        enabledExplore = boolean("enabledExplore"),
        jsLib = string("jsLib"),
        enabledCookieJar = optionalBoolean("enabledCookieJar"),
        concurrentRate = string("concurrentRate"),
        header = string("header"),
        loginUrl = string("loginUrl"),
        loginUi = string("loginUi"),
        loginCheckJs = string("loginCheckJs"),
        coverDecodeJs = string("coverDecodeJs"),
        bookSourceComment = string("bookSourceComment"),
        variableComment = string("variableComment"),
        lastUpdateTime = long("lastUpdateTime"),
        respondTime = long("respondTime"),
        weight = int("weight"),
        exploreUrl = string("exploreUrl"),
        exploreScreen = string("exploreScreen"),
        ruleExplore = sourceRule.stringToExploreRule(string("ruleExplore")),
        searchUrl = string("searchUrl"),
        ruleSearch = sourceRule.stringToSearchRule(string("ruleSearch")),
        ruleBookInfo = sourceRule.stringToBookInfoRule(string("ruleBookInfo")),
        ruleToc = sourceRule.stringToTocRule(string("ruleToc")),
        ruleContent = sourceRule.stringToContentRule(string("ruleContent")),
        ruleReview = sourceRule.stringToReviewRule(string("ruleReview")),
    )

    fun readBookChapter() = BookChapter(
        url = checkNotNull(string("url")),
        title = checkNotNull(string("title")),
        isVolume = boolean("isVolume"),
        baseUrl = checkNotNull(string("baseUrl")),
        bookUrl = checkNotNull(string("bookUrl")),
        index = int("index"),
        isVip = boolean("isVip"),
        isPay = boolean("isPay"),
        resourceUrl = string("resourceUrl"),
        tag = string("tag"),
        wordCount = string("wordCount"),
        start = optionalLong("start"),
        end = optionalLong("end"),
        startFragmentId = string("startFragmentId"),
        endFragmentId = string("endFragmentId"),
        variable = string("variable"),
    )

    fun readReplaceRule() = ReplaceRule(
        id = long("id"),
        name = checkNotNull(string("name")),
        group = string("group"),
        pattern = checkNotNull(string("pattern")),
        replacement = checkNotNull(string("replacement")),
        scope = string("scope"),
        scopeTitle = boolean("scopeTitle"),
        scopeContent = boolean("scopeContent"),
        excludeScope = string("excludeScope"),
        isEnabled = boolean("isEnabled"),
        isRegex = boolean("isRegex"),
        timeoutMillisecond = long("timeoutMillisecond"),
        order = int("sortOrder"),
    )

    fun readSearchBook() = SearchBook(
        bookUrl = checkNotNull(string("bookUrl")),
        origin = checkNotNull(string("origin")),
        originName = checkNotNull(string("originName")),
        type = int("type"),
        name = checkNotNull(string("name")),
        author = checkNotNull(string("author")),
        kind = string("kind"),
        coverUrl = string("coverUrl"),
        intro = string("intro"),
        wordCount = string("wordCount"),
        latestChapterTitle = string("latestChapterTitle"),
        tocUrl = checkNotNull(string("tocUrl")),
        time = long("time"),
        variable = string("variable"),
        originOrder = int("originOrder"),
        chapterWordCountText = string("chapterWordCountText"),
        chapterWordCount = int("chapterWordCount"),
        respondTime = int("respondTime"),
    )

    fun readSearchKeyword() = SearchKeyword(
        word = checkNotNull(string("word")),
        usage = int("usage"),
        lastUseTime = long("lastUseTime"),
    )

    fun readCookie() = Cookie(
        url = checkNotNull(string("url")),
        cookie = checkNotNull(string("cookie")),
    )

    fun readRssSource() = RssSource(
        sourceUrl = checkNotNull(string("sourceUrl")),
        sourceName = checkNotNull(string("sourceName")),
        sourceIcon = checkNotNull(string("sourceIcon")),
        sourceGroup = string("sourceGroup"),
        sourceComment = string("sourceComment"),
        enabled = boolean("enabled"),
        variableComment = string("variableComment"),
        jsLib = string("jsLib"),
        enabledCookieJar = optionalBoolean("enabledCookieJar"),
        concurrentRate = string("concurrentRate"),
        header = string("header"),
        loginUrl = string("loginUrl"),
        loginUi = string("loginUi"),
        loginCheckJs = string("loginCheckJs"),
        coverDecodeJs = string("coverDecodeJs"),
        sortUrl = string("sortUrl"),
        singleUrl = boolean("singleUrl"),
        articleStyle = int("articleStyle"),
        ruleArticles = string("ruleArticles"),
        ruleNextPage = string("ruleNextPage"),
        ruleTitle = string("ruleTitle"),
        rulePubDate = string("rulePubDate"),
        ruleDescription = string("ruleDescription"),
        ruleImage = string("ruleImage"),
        ruleLink = string("ruleLink"),
        ruleContent = string("ruleContent"),
        contentWhitelist = string("contentWhitelist"),
        contentBlacklist = string("contentBlacklist"),
        shouldOverrideUrlLoading = string("shouldOverrideUrlLoading"),
        style = string("style"),
        enableJs = boolean("enableJs"),
        loadWithBaseUrl = boolean("loadWithBaseUrl"),
        injectJs = string("injectJs"),
        lastUpdateTime = long("lastUpdateTime"),
        customOrder = int("customOrder"),
    )

    fun readBookmark() = Bookmark(
        time = long("time"),
        bookName = checkNotNull(string("bookName")),
        bookAuthor = checkNotNull(string("bookAuthor")),
        chapterIndex = int("chapterIndex"),
        chapterPos = int("chapterPos"),
        chapterName = checkNotNull(string("chapterName")),
        bookText = checkNotNull(string("bookText")),
        content = checkNotNull(string("content")),
    )

    fun readRssArticle() = RssArticle(
        origin = checkNotNull(string("origin")),
        sort = checkNotNull(string("sort")),
        title = checkNotNull(string("title")),
        order = long("order"),
        link = checkNotNull(string("link")),
        pubDate = string("pubDate"),
        description = string("description"),
        content = string("content"),
        image = string("image"),
        group = checkNotNull(string("group")),
        read = boolean("read"),
        variable = string("variable"),
    )

    fun readRssReadRecord() = RssReadRecord(
        record = checkNotNull(string("record")),
        title = string("title"),
        readTime = optionalLong("readTime"),
        read = boolean("read"),
    )

    fun readRssStar() = RssStar(
        origin = checkNotNull(string("origin")),
        sort = checkNotNull(string("sort")),
        title = checkNotNull(string("title")),
        starTime = long("starTime"),
        link = checkNotNull(string("link")),
        pubDate = string("pubDate"),
        description = string("description"),
        content = string("content"),
        image = string("image"),
        group = checkNotNull(string("group")),
        variable = string("variable"),
    )

    fun readTxtTocRule() = TxtTocRule(
        id = long("id"),
        name = checkNotNull(string("name")),
        rule = checkNotNull(string("rule")),
        example = string("example"),
        serialNumber = int("serialNumber"),
        enable = boolean("enable"),
    )

    fun readReadRecord() = ReadRecord(
        deviceId = checkNotNull(string("deviceId")),
        bookName = checkNotNull(string("bookName")),
        readTime = long("readTime"),
        lastRead = long("lastRead"),
    )

    fun readHttpTTS() = HttpTTS(
        id = long("id"),
        name = checkNotNull(string("name")),
        url = checkNotNull(string("url")),
        contentType = string("contentType"),
        concurrentRate = string("concurrentRate"),
        loginUrl = string("loginUrl"),
        loginUi = string("loginUi"),
        header = string("header"),
        jsLib = string("jsLib"),
        enabledCookieJar = optionalBoolean("enabledCookieJar"),
        loginCheckJs = string("loginCheckJs"),
        lastUpdateTime = long("lastUpdateTime"),
    )

    fun readCache() = Cache(
        key = checkNotNull(string("key")),
        value = string("value"),
        deadline = long("deadline"),
    )

    fun readRuleSub() = RuleSub(
        id = long("id"),
        name = checkNotNull(string("name")),
        url = checkNotNull(string("url")),
        type = int("type"),
        customOrder = int("customOrder"),
        autoUpdate = boolean("autoUpdate"),
        update = long("update"),
    )

    fun readDictRule() = DictRule(
        name = checkNotNull(string("name")),
        urlRule = checkNotNull(string("urlRule")),
        showRule = checkNotNull(string("showRule")),
        enabled = boolean("enabled"),
        sortNumber = int("sortNumber"),
    )

    fun readKeyboardAssist() = KeyboardAssist(
        type = int("type"),
        key = checkNotNull(string("key")),
        value = checkNotNull(string("value")),
        serialNo = int("serialNo"),
    )

    fun readServer() = Server(
        id = long("id"),
        name = checkNotNull(string("name")),
        type = Server.TYPE.valueOf(checkNotNull(string("type"))),
        config = string("config"),
        sortNumber = int("sortNumber"),
    )

    fun readBookSourcePart() = BookSourcePart(
        bookSourceUrl = checkNotNull(string("bookSourceUrl")),
        bookSourceName = checkNotNull(string("bookSourceName")),
        bookSourceGroup = string("bookSourceGroup"),
        customOrder = int("customOrder"),
        enabled = boolean("enabled"),
        enabledExplore = boolean("enabledExplore"),
        hasLoginUrl = boolean("hasLoginUrl"),
        lastUpdateTime = long("lastUpdateTime"),
        respondTime = long("respondTime"),
        weight = int("weight"),
        hasExploreUrl = boolean("hasExploreUrl"),
    )

    fun readReadRecordShow() = ReadRecordShow(
        bookName = checkNotNull(string("bookName")),
        readTime = long("readTime"),
        lastRead = long("lastRead"),
    )
}

internal fun bindBook(row: Book): Array<Any?> = arrayOf(
    row.bookUrl, row.tocUrl, row.origin, row.originName,
    row.name, row.author, row.kind, row.customTag,
    row.coverUrl, row.customCoverUrl, row.intro, row.customIntro,
    row.charset, row.type, row.group, row.latestChapterTitle,
    row.latestChapterTime, row.lastCheckTime, row.lastCheckCount, row.totalChapterNum,
    row.durChapterTitle, row.durChapterIndex, row.durChapterPos, row.durChapterTime,
    row.wordCount, row.canUpdate, row.order, row.originOrder,
    row.variable, bookConfig.readConfigToString(row.readConfig), row.syncTime,
)

internal fun bindBookGroup(row: BookGroup): Array<Any?> = arrayOf(
    row.groupId, row.groupName, row.cover, row.order,
    row.enableRefresh, row.show, row.bookSort,
)

internal fun bindBookSource(row: BookSource): Array<Any?> = arrayOf(
    row.bookSourceUrl, row.bookSourceName, row.bookSourceGroup, row.bookSourceType,
    row.bookUrlPattern, row.customOrder, row.enabled, row.enabledExplore,
    row.jsLib, row.enabledCookieJar, row.concurrentRate, row.header,
    row.loginUrl, row.loginUi, row.loginCheckJs, row.coverDecodeJs,
    row.bookSourceComment, row.variableComment, row.lastUpdateTime, row.respondTime,
    row.weight, row.exploreUrl, row.exploreScreen, sourceRule.exploreRuleToString(row.ruleExplore),
    row.searchUrl, sourceRule.searchRuleToString(row.ruleSearch), sourceRule.bookInfoRuleToString(row.ruleBookInfo), sourceRule.tocRuleToString(row.ruleToc),
    sourceRule.contentRuleToString(row.ruleContent), sourceRule.reviewRuleToString(row.ruleReview),
)

internal fun bindBookChapter(row: BookChapter): Array<Any?> = arrayOf(
    row.url, row.title, row.isVolume, row.baseUrl,
    row.bookUrl, row.index, row.isVip, row.isPay,
    row.resourceUrl, row.tag, row.wordCount, row.start,
    row.end, row.startFragmentId, row.endFragmentId, row.variable,
)

internal fun bindReplaceRule(row: ReplaceRule): Array<Any?> = arrayOf(
    row.id, row.name, row.group, row.pattern,
    row.replacement, row.scope, row.scopeTitle, row.scopeContent,
    row.excludeScope, row.isEnabled, row.isRegex, row.timeoutMillisecond,
    row.order,
)

internal fun bindSearchBook(row: SearchBook): Array<Any?> = arrayOf(
    row.bookUrl, row.origin, row.originName, row.type,
    row.name, row.author, row.kind, row.coverUrl,
    row.intro, row.wordCount, row.latestChapterTitle, row.tocUrl,
    row.time, row.variable, row.originOrder, row.chapterWordCountText,
    row.chapterWordCount, row.respondTime,
)

internal fun bindSearchKeyword(row: SearchKeyword): Array<Any?> = arrayOf(
    row.word, row.usage, row.lastUseTime,
)

internal fun bindCookie(row: Cookie): Array<Any?> = arrayOf(
    row.url, row.cookie,
)

internal fun bindRssSource(row: RssSource): Array<Any?> = arrayOf(
    row.sourceUrl, row.sourceName, row.sourceIcon, row.sourceGroup,
    row.sourceComment, row.enabled, row.variableComment, row.jsLib,
    row.enabledCookieJar, row.concurrentRate, row.header, row.loginUrl,
    row.loginUi, row.loginCheckJs, row.coverDecodeJs, row.sortUrl,
    row.singleUrl, row.articleStyle, row.ruleArticles, row.ruleNextPage,
    row.ruleTitle, row.rulePubDate, row.ruleDescription, row.ruleImage,
    row.ruleLink, row.ruleContent, row.contentWhitelist, row.contentBlacklist,
    row.shouldOverrideUrlLoading, row.style, row.enableJs, row.loadWithBaseUrl,
    row.injectJs, row.lastUpdateTime, row.customOrder,
)

internal fun bindBookmark(row: Bookmark): Array<Any?> = arrayOf(
    row.time, row.bookName, row.bookAuthor, row.chapterIndex,
    row.chapterPos, row.chapterName, row.bookText, row.content,
)

internal fun bindRssArticle(row: RssArticle): Array<Any?> = arrayOf(
    row.origin, row.sort, row.title, row.order,
    row.link, row.pubDate, row.description, row.content,
    row.image, row.group, row.read, row.variable,
)

internal fun bindRssReadRecord(row: RssReadRecord): Array<Any?> = arrayOf(
    row.record, row.title, row.readTime, row.read,
)

internal fun bindRssStar(row: RssStar): Array<Any?> = arrayOf(
    row.origin, row.sort, row.title, row.starTime,
    row.link, row.pubDate, row.description, row.content,
    row.image, row.group, row.variable,
)

internal fun bindTxtTocRule(row: TxtTocRule): Array<Any?> = arrayOf(
    row.id, row.name, row.rule, row.example,
    row.serialNumber, row.enable,
)

internal fun bindReadRecord(row: ReadRecord): Array<Any?> = arrayOf(
    row.deviceId, row.bookName, row.readTime, row.lastRead,
)

internal fun bindHttpTTS(row: HttpTTS): Array<Any?> = arrayOf(
    row.id, row.name, row.url, row.contentType,
    row.concurrentRate, row.loginUrl, row.loginUi, row.header,
    row.jsLib, row.enabledCookieJar, row.loginCheckJs, row.lastUpdateTime,
)

internal fun bindCache(row: Cache): Array<Any?> = arrayOf(
    row.key, row.value, row.deadline,
)

internal fun bindRuleSub(row: RuleSub): Array<Any?> = arrayOf(
    row.id, row.name, row.url, row.type,
    row.customOrder, row.autoUpdate, row.update,
)

internal fun bindDictRule(row: DictRule): Array<Any?> = arrayOf(
    row.name, row.urlRule, row.showRule, row.enabled,
    row.sortNumber,
)

internal fun bindKeyboardAssist(row: KeyboardAssist): Array<Any?> = arrayOf(
    row.type, row.key, row.value, row.serialNo,
)

internal fun bindServer(row: Server): Array<Any?> = arrayOf(
    row.id, row.name, row.type.name, row.config,
    row.sortNumber,
)
