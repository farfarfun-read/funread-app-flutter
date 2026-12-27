package com.farfarfun.funread.model.analyzeRule

import androidx.annotation.Keep
import com.script.CompiledScript
import com.script.buildScriptBindings
import com.script.rhino.RhinoScriptEngine
import com.farfarfun.funread.data.entities.BaseBook
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.help.source.getShareScope
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.model.webBook.uniqueByUrl
import com.farfarfun.funread.help.source.decodeRuleMap
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.getOrPutLimit
import com.farfarfun.funread.utils.isDataUrl
import com.farfarfun.funread.utils.isJson
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.splitNotBlank
import com.farfarfun.funread.utils.stackTraceStr
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import com.farfarfun.funread.utils.unescapeHtml4
import org.jsoup.nodes.Node
import org.mozilla.javascript.NativeObject
import org.mozilla.javascript.Scriptable
import java.lang.ref.WeakReference
import java.net.URL
import java.util.Locale
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/**
 * 解析规则获取结果
 */
@Keep
@Suppress("unused", "RegExpRedundantEscape", "MemberVisibilityCanBePrivate")
class AnalyzeRule(
    private var ruleData: RuleDataInterface? = null,
    private val source: BaseSource? = null,
    private val preUpdateJs: Boolean = false
) : JsExtensions {

    private val book get() = ruleData as? BaseBook
    private val rssArticle get() = ruleData as? RssArticle

    private var chapter: BookChapter? = null
    private var nextChapterUrl: String? = null
    private var content: Any? = null
    private var baseUrl: String? = null
    private var redirectUrl: URL? = null
    private var isJSON: Boolean = false
    private var isRegex: Boolean = false

    private var analyzeByXPath: AnalyzeByXPath? = null
    private var analyzeByJSoup: AnalyzeByJSoup? = null
    private var analyzeByJSonPath: AnalyzeByJSonPath? = null

    private val stringRuleCache = hashMapOf<String, List<SourceRule>>()
    private val regexCache = hashMapOf<String, Regex?>()
    private val scriptCache = hashMapOf<String, CompiledScript>()
    private var topScopeRef: WeakReference<Scriptable>? = null
    private var evalJSCallCount = 0

    private var coroutineContext: CoroutineContext = EmptyCoroutineContext

    private var loggedNonStandardJSON = false

    @JvmOverloads
    fun setContent(content: Any?, baseUrl: String? = null): AnalyzeRule {
        if (content == null) throw AssertionError("内容不可空（Content cannot be null）")
        this.content = content
        isJSON = when (content) {
            is Node -> false
            else -> content.toString().isJson()
        }
        setBaseUrl(baseUrl)
        analyzeByXPath = null
        analyzeByJSoup = null
        analyzeByJSonPath = null
        return this
    }

    fun setBaseUrl(baseUrl: String?): AnalyzeRule {
        baseUrl?.let {
            this.baseUrl = baseUrl
        }
        return this
    }

    fun setRedirectUrl(url: String): URL? {
        if (url.isDataUrl()) {
            return redirectUrl
        }
        try {
            redirectUrl = URL(url)
        } catch (e: Exception) {
            log("URL($url) error\n${e.localizedMessage}")
        }
        return redirectUrl
    }

    private fun xpath(value: Any) = if (value != content) AnalyzeByXPath(value)
        else analyzeByXPath ?: AnalyzeByXPath(checkNotNull(content)).also { analyzeByXPath = it }

    private fun html(value: Any) = if (value != content) AnalyzeByJSoup(value)
        else analyzeByJSoup ?: AnalyzeByJSoup(checkNotNull(content)).also { analyzeByJSoup = it }

    private fun json(value: Any) = if (value != content) AnalyzeByJSonPath(value)
        else analyzeByJSonPath ?: AnalyzeByJSonPath(checkNotNull(content)).also { analyzeByJSonPath = it }

    private fun textResult(input: Any?, rules: List<SourceRule>, list: Boolean, url: Boolean = false): Any? {
        if (input == null || rules.isEmpty()) return null
        if (input is NativeObject) {
            val stage = rules.first()
            putRule(stage.putMap)
            stage.makeUpRule(input)
            val value = if (stage.getParamSize() > 1) stage.rule else input[stage.rule] ?: return null
            return if (list) replaceValues(value, stage) else replaceRegex(value.toString(), stage)
        }
        var result: Any? = input
        for (stage in rules) {
            putRule(stage.putMap)
            stage.makeUpRule(result)
            val value = result ?: continue
            val rule = stage.rule
            result = when {
                list && rule.isEmpty() -> value
                !list && rule.isBlank() && stage.replaceRegex.isNotEmpty() -> value
                stage.mode == Mode.Js -> evalJS(rule, value)
                stage.mode == Mode.Json -> if (list) json(value).getStringList(rule) else json(value).getString(rule)
                stage.mode == Mode.XPath -> if (list) xpath(value).getStringList(rule) else xpath(value).getString(rule)
                stage.mode == Mode.Regex -> rule
                list -> html(value).getStringList(rule)
                url -> html(value).getString0(rule)
                else -> html(value).getString(rule)
            }
            result = if (list) replaceValues(result, stage)
                else if (stage.replaceRegex.isNotEmpty() && result != null) replaceRegex(result.toString(), stage)
                else result
        }
        return result
    }

    private fun replaceValues(value: Any?, stage: SourceRule): Any? = when {
        stage.replaceRegex.isEmpty() -> value
        value is List<*> -> value.map { replaceRegex(it.toString(), stage) }
        else -> replaceRegex(value.toString(), stage)
    }

    /**
     * 获取文本列表
     */
    @JvmOverloads
    fun getStringList(rule: String?, mContent: Any? = null, isUrl: Boolean = false): List<String>? {
        if (rule.isNullOrEmpty()) return null
        val ruleList = splitSourceRuleCacheString(rule)
        return getStringList(ruleList, mContent, isUrl)
    }

    @JvmOverloads
    fun getStringList(
        ruleList: List<SourceRule>,
        mContent: Any? = null,
        isUrl: Boolean = false
    ): List<String>? {
        var result = textResult(mContent ?: content, ruleList, list = true) ?: return null
        if (result is String) {
            result = result.split("\n")
        }
        if (isUrl) return resolvedRuleUrls(redirectUrl, result as? List<*> ?: emptyList<Any>())
        @Suppress("UNCHECKED_CAST")
        return result as? List<String>
    }

    /**
     * 获取文本
     */
    @JvmOverloads
    fun getString(ruleStr: String?, mContent: Any? = null, isUrl: Boolean = false): String {
        if (ruleStr.isNullOrEmpty()) return ""
        val ruleList = splitSourceRuleCacheString(ruleStr)
        return getString(ruleList, mContent, isUrl)
    }

    fun getString(ruleStr: String?, unescape: Boolean): String {
        if (ruleStr.isNullOrEmpty()) return ""
        val ruleList = splitSourceRuleCacheString(ruleStr)
        return getString(ruleList, unescape = unescape)
    }

    @JvmOverloads
    fun getString(
        ruleList: List<SourceRule>,
        mContent: Any? = null,
        isUrl: Boolean = false,
        unescape: Boolean = true
    ): String {
        val resultStr = textResult(mContent ?: content, ruleList, list = false, url = isUrl)?.toString().orEmpty()
        val str = if (unescape && resultStr.indexOf('&') > -1) {
            unescapeHtml4(resultStr)
        } else {
            resultStr
        }
        if (isUrl) {
            return if (str.isBlank()) {
                baseUrl ?: ""
            } else {
                NetworkUtils.getAbsoluteURL(redirectUrl, str)
            }
        }
        return str
    }

    fun getElement(ruleStr: String): Any? = elements(ruleStr, list = false)

    @Suppress("UNCHECKED_CAST")
    fun getElements(ruleStr: String): List<Any> =
        (elements(ruleStr, list = true) ?: ArrayList<Any>()) as List<Any>

    private fun elements(input: String, list: Boolean): Any? {
        val rules = splitSourceRule(input, true)
        if (rules.isEmpty() || content == null) return null
        var result = content
        for (stage in rules) {
            putRule(stage.putMap)
            // Element lists run the raw selector, single-element reads expand variables.
            if (!list) stage.makeUpRule(result)
            val value = result ?: continue
            val rule = stage.rule
            result = when (stage.mode) {
                Mode.Regex -> {
                    val patterns = rule.splitNotBlank("&&")
                    if (list) AnalyzeByRegex.getElements(value.toString(), patterns)
                    else AnalyzeByRegex.getElement(value.toString(), patterns)
                }
                Mode.Js -> evalJS(rule, value)
                Mode.Json -> if (list) json(value).getList(rule) else json(value).getObject(rule)
                Mode.XPath -> xpath(value).getElements(rule)
                Mode.Default -> html(value).getElements(rule)
            }
            if (!list && stage.replaceRegex.isNotEmpty()) result = replaceRegex(result.toString(), stage)
        }
        return result
    }

    /**
     * 保存变量
     */
    private fun putRule(map: Map<String, String>) {
        for ((key, value) in map) {
            put(key, getString(value))
        }
    }

    /**
     * 分离put规则
     */
    private fun splitPutRule(ruleStr: String, putMap: HashMap<String, String>): String {
        var vRuleStr = ruleStr
        if ('@' !in ruleStr) return ruleStr
        fun applyPut(start: Int, end: Int) {
            vRuleStr = vRuleStr.replace(ruleStr.substring(start, end), "")
            val putJsonStr = ruleStr.substring(start + 5, end)
            decodeRuleMap(putJsonStr) {
                if (!loggedNonStandardJSON) {
                    Debug.log("≡@put 规则 JSON 格式不规范，请改为规范格式")
                    loggedNonStandardJSON = true
                }
            }?.let { putMap.putAll(it) }
        }
        forEachPut(ruleStr, ::applyPut)
        return vRuleStr
    }

    /**
     * 正则替换
     */
    private fun replaceRegex(result: String, rule: SourceRule): String {
        if (rule.replaceRegex.isEmpty()) return result
        val replaceRegex = rule.replaceRegex
        val replacement = rule.replacement
        literalReplacement(result, replaceRegex, replacement, rule.replaceFirst)?.let { return it }
        val regex = compileRegexCache(replaceRegex)
        if (rule.replaceFirst) {
            /* ##match##replace### 获取第一个匹配到的结果并进行替换 */
            if (regex != null) kotlin.runCatching {
                val pattern = regex.toPattern()
                val matcher = pattern.matcher(result)
                return if (matcher.find()) {
                    matcher.group(0)!!.replaceFirst(regex, replacement)
                } else {
                    ""
                }
            }
            return replacement
        } else {
            /* ##match##replace 替换*/
            if (regex != null) kotlin.runCatching {
                return result.replace(regex, replacement)
            }
            return result.replace(replaceRegex, replacement)
        }
    }

    private fun compileRegexCache(regex: String): Regex? {
        return regexCache.getOrPutLimit(regex, 16) {
            try {
                regex.toRegex()
            } catch (e: Exception) {
                null
            }
        }
    }

    /**
     * getString 类规则缓存
     */
    private fun splitSourceRuleCacheString(ruleStr: String?): List<SourceRule> {
        if (ruleStr.isNullOrEmpty()) return emptyList()
        return stringRuleCache.getOrPut(ruleStr) {
            splitSourceRule(ruleStr)
        }
    }

    /**
     * 分解规则生成规则列表
     */
    fun splitSourceRule(ruleStr: String?, allInOne: Boolean = false): List<SourceRule> {
        if (ruleStr.isNullOrEmpty()) return emptyList()
        val ruleList = ArrayList<SourceRule>()
        val skipColon = allInOne && ruleStr.startsWith(":")
        if (skipColon) isRegex = true
        val mode = if (isRegex) Mode.Regex else Mode.Default
        ruleStr.forEachRulePart(skipColon = skipColon) { kind, body ->
            ruleList.add(SourceRule(body, if (kind == 1) Mode.Js else mode))
        }
        return ruleList
    }

    private fun getOrCreateSingleSourceRule(rule: String): List<SourceRule> {
        return stringRuleCache.getOrPutLimit(rule, 16) {
            listOf(SourceRule(rule))
        }
    }

    /**
     * 规则类
     */
    inner class SourceRule internal constructor(
        ruleStr: String,
        internal var mode: Mode = Mode.Default
    ) {
        internal var rule: String
        internal var replaceRegex = ""
        internal var replacement = ""
        internal var replaceFirst = false
        internal val putMap = HashMap<String, String>()
        private val params: IntArray
        private val template: String

        init {
            val prefix = if (mode == Mode.Js || mode == Mode.Regex) 0 else rulePrefix(ruleStr, isJSON)
            mode = when (prefix) {
                1, 2 -> Mode.Default
                3, 6 -> Mode.XPath
                4, 5 -> Mode.Json
                else -> mode
            }
            rule = when (prefix) {
                2 -> ruleStr.substring(2)
                3 -> ruleStr.substring(7)
                4 -> ruleStr.substring(6)
                else -> ruleStr
            }
            //分离put
            rule = splitPutRule(rule, putMap)
            template = rule
            params = parseRuleParams(template)
            if (params[0] == 1 && mode != Mode.Js) mode = Mode.Regex
        }

        fun makeUpRule(result: Any?) {
            rule = template.renderRule(params, result) { kind, text ->
                when (kind) {
                    -3 -> getString(getOrCreateSingleSourceRule(text))
                    -2 -> get(text)
                    -1 -> when (val value = evalJS(text, result)) {
                        null -> ""
                        is Double -> if (value % 1.0 == 0.0) String.format(Locale.ROOT, "%.0f", value)
                            else value.toString()
                        else -> value.toString()
                    }
                    else -> error("无效规则参数")
                }
            }
            if ("##" in rule) splitReplacement() else rule = rule.trim()
        }

        fun getParamSize() = params.size / 3
    }

    enum class Mode {
        XPath, Json, Default, Js, Regex
    }

    /**
     * 保存数据
     */
    fun put(key: String, value: String): String {
        if (key == "bookName" || key == "title") {
            Debug.log("≡变量 $key 在特定情况下会被覆盖，建议使用其他键名")
        }
        chapter?.putVariable(key, value)
            ?: book?.putVariable(key, value)
            ?: ruleData?.putVariable(key, value)
            ?: source?.put(key, value)
        return value
    }

    /**
     * 获取保存的数据
     */
    fun get(key: String): String {
        when (key) {
            "bookName" -> book?.let {
                return it.name
            }

            "title" -> chapter?.let {
                return it.title
            }
        }
        return chapter?.getVariable(key)?.takeIf { it.isNotEmpty() }
            ?: book?.getVariable(key)?.takeIf { it.isNotEmpty() }
            ?: ruleData?.getVariable(key)?.takeIf { it.isNotEmpty() }
            ?: source?.get(key)?.takeIf { it.isNotEmpty() }
            ?: ""
    }

    /**
     * 执行JS
     */
    fun evalJS(jsStr: String, result: Any? = null): Any? {
        val bindings = buildScriptBindings { bindings ->
            bindings["java"] = this
            bindings["cookie"] = CookieStore
            bindings["cache"] = CacheManager
            bindings["source"] = source
            bindings["book"] = book
            bindings["result"] = result
            bindings["baseUrl"] = baseUrl
            bindings["chapter"] = chapter
            bindings["title"] = chapter?.title
            bindings["src"] = content
            bindings["nextChapterUrl"] = nextChapterUrl
            bindings["rssArticle"] = rssArticle
        }
        val topScope = source?.getShareScope(coroutineContext) ?: topScopeRef?.get()
        val scope = if (topScope == null) {
            RhinoScriptEngine.getRuntimeScope(bindings).apply {
                if (evalJSCallCount++ > 16) {
                    topScopeRef = WeakReference(prototype)
                }
            }
        } else {
            bindings.apply {
                prototype = topScope
            }
        }
        val script = compileScriptCache(jsStr)
        val result = script.eval(scope, coroutineContext)
        return result
    }

    private fun compileScriptCache(jsStr: String): CompiledScript {
        return scriptCache.getOrPutLimit(jsStr, 16) {
            RhinoScriptEngine.compile(jsStr)
        }
    }

    override fun getSource(): BaseSource? {
        return source
    }

    /**
     * js实现跨域访问,不能删
     */
    override fun ajax(url: Any): String? {
        val urlStr = if (url is List<*>) {
            url.firstOrNull().toString()
        } else {
            url.toString()
        }
        val analyzeUrl = AnalyzeUrl(
            urlStr,
            source = source,
            ruleData = book,
            coroutineContext = coroutineContext
        )
        return kotlin.runCatching {
            analyzeUrl.getStrResponse().body
        }.onFailure {
            coroutineContext.ensureActive()
            log("ajax(${urlStr}) error\n${it.stackTraceToString()}")
            it.printOnDebug()
        }.getOrElse {
            it.stackTraceStr
        }
    }

    fun reGetBook() = updateBook(search = true)

    fun refreshTocUrl() = updateBook(search = false)

    private fun updateBook(search: Boolean) {
        if (!preUpdateJs) throw NoStackTraceException("只能在 preUpdateJs 中调用")
        val bookSource = source as? BookSource ?: return
        val book = this.book as? Book ?: return
        runBlocking(coroutineContext) {
            withTimeout(1800000) {
                if (search) {
                    val result = WebBook.preciseSearchAwait(bookSource, book.name, book.author).getOrThrow()
                    book.bookUrl = result.bookUrl
                    result.variableMap.forEach { (key, value) -> book.putVariable(key, value) }
                }
                WebBook.getBookInfoAwait(bookSource, book, false)
            }
        }
    }

    companion object {
        fun AnalyzeRule.setCoroutineContext(context: CoroutineContext): AnalyzeRule {
            coroutineContext = context.minusKey(ContinuationInterceptor)
            return this
        }

        fun AnalyzeRule.setRuleData(ruleData: RuleDataInterface?): AnalyzeRule {
            this.ruleData = ruleData
            return this
        }

        fun AnalyzeRule.setNextChapterUrl(nextChapterUrl: String?): AnalyzeRule {
            this.nextChapterUrl = nextChapterUrl
            return this
        }

        fun AnalyzeRule.setChapter(chapter: BookChapter?): AnalyzeRule {
            this.chapter = chapter
            return this
        }

    }

}

internal fun resolvedRuleUrls(base: URL?, values: List<*>): ArrayList<String> {
    val urls = ArrayList<String>(values.size)
    for (value in values) {
        val url = NetworkUtils.getAbsoluteURL(base, value.toString())
        if (url.isNotEmpty()) urls.add(url)
    }
    if (urls.size < 2) return urls
    return urls.uniqueByUrl(fromEnd = false, reverse = false) { it }
}
