package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.exception.RegexTimeoutException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.ChineseUtils
import com.farfarfun.funread.utils.replace
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import java.util.concurrent.Callable
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CancellationException

// One ordered query supplies both lists. A chapter keeps the same snapshot through title removal,
// replacement and reattaching the heading, even if a rule is edited in another window.
internal class ContentRules private constructor(private val revision: Long, rows: List<ReplaceRule>) {
    val titles = rows.filter { it.scopeTitle }
    val content = rows.filter { it.scopeContent }
    val stale get() = revision != generation.get()

    companion object {
        private val generation = AtomicLong()

        fun load(name: String, origin: String) =
            ContentRules(generation.get(), appDb.replaceRuleDao.findEnabledByScope(name, origin))

        fun invalidate() { generation.incrementAndGet() }

        fun disableTimedOut(rule: ReplaceRule): Boolean {
            val dao = appDb.replaceRuleDao
            val disabled = appDb.runInTransaction(Callable {
                val stored = dao.findById(rule.id) ?: return@Callable false
                // ReplaceRule.equals uses the id only. A delayed timeout cannot disable a repaired rule.
                if (!stored.isEnabled || !stored.isRegex || !stored.sameContent(rule)) return@Callable false
                dao.enable(stored.id, false)
                true
            })
            invalidate()
            return disabled
        }
    }
}

internal fun titleMarkerBook(name: String, origin: String) = appDb.bookDao.getBookByOrigin(name, origin)

internal fun readerTitle(
    title: String, rules: List<ReplaceRule>?, useReplace: Boolean, chineseConvert: Boolean
): String {
    val plain = title.replace(AppPattern.rnRegex, "")
    val value = if (chineseConvert) when (AppConfig.chineseConverterType) {
        1 -> ChineseUtils.t2s(plain)
        2 -> ChineseUtils.s2t(plain)
        else -> plain
    } else plain
    return if (useReplace && rules != null) rules.applyToReading(value, title = true) else value
}

internal fun List<ReplaceRule>.applyToReading(
    input: String, title: Boolean, effective: MutableList<ReplaceRule>? = null
): String {
    var text = input
    for (rule in this) {
        if (!rule.isEnabled || rule.pattern.isEmpty()) continue
        try {
            val replacement = if (rule.isRegex) {
                text.replace(rule.regex, rule.replacement, rule.getValidTimeoutMillisecond())
            } else rule.replaceLiteral(text)
            if (text != replacement && (!title || replacement.isNotBlank())) {
                effective?.add(rule)
                text = replacement
            }
        } catch (error: RegexTimeoutException) {
            val disabled = ContentRules.disableTimedOut(rule)
            // The same snapshot is reused by TOC rows and by rules targeting title and body.
            rule.isEnabled = false
            if (!title && disabled) text = rule.name + error.stackTraceStr
        } catch (_: CancellationException) {
            if (title) break
        } catch (error: Exception) {
            val message = if (title) "${rule.name}替换出错" else "替换净化: 规则 ${rule.name}替换出错"
            AppLog.put(message, error)
            appCtx.toastOnUi(message)
        }
    }
    return text
}
