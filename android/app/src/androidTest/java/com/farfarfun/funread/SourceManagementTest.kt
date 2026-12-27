package com.farfarfun.funread

import androidx.test.ext.junit.runners.AndroidJUnit4
import com.farfarfun.funread.api.ContentRules
import com.farfarfun.funread.api.applyToReading
import com.farfarfun.funread.api.SourceValidation
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.api.saveValidation
import kotlinx.coroutines.runBlocking
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.changeGroup
import com.farfarfun.funread.api.deleteBookSelection
import com.farfarfun.funread.api.deleteReplacementRules
import com.farfarfun.funread.api.deleteRssSelection
import com.farfarfun.funread.api.editBookSourceGroups
import com.farfarfun.funread.api.editRssSourceGroups
import com.farfarfun.funread.api.enableBookSources
import com.farfarfun.funread.api.enableRssSources
import com.farfarfun.funread.api.reorderBookSources
import com.farfarfun.funread.api.reorderRssSources
import com.farfarfun.funread.api.replacementRule
import com.farfarfun.funread.api.saveReplacementRule
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.model.splitGroups
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class SourceManagementTest {
    @Test
    fun validationPreservesConcurrentChanges() = runBlocking {
        val dao = appDb.bookSourceDao
        val key = "https://validate.invalid/${System.nanoTime()}"
        val source = BookSource(bookSourceUrl = key, bookSourceName = "A", bookSourceGroup = "Old",
            bookSourceComment = "Note", searchUrl = "/start", lastUpdateTime = 2)
        val result = source.copy(bookSourceGroup = "Old,搜索失效", bookSourceComment = "Error", respondTime = 15)
        fun row() = checkNotNull(dao.getBookSource(key))
        try {
            dao.insert(source)
            val part = checkNotNull(dao.getBookSourcePart(key))
            val batch = SourceValidation(listOf(part, part))
            part.bookSourceName = "Other"
            check(batch.rows.single().bookSourceName == "A")
            dao.update(source.copy(enabled = false, customOrder = 14, weight = 10))
            check(saveValidation(source, result))
            val saved = row()
            check(!saved.enabled && saved.customOrder == 14 && saved.weight == 10)
            check(saved.bookSourceGroup == result.bookSourceGroup && saved.bookSourceComment == "Error")
            check(saved.respondTime == 15L)
            dao.update(saved.copy(searchUrl = "/changed"))
            check(!saveValidation(saved, source))
            check(row().searchUrl == "/changed")
            dao.update(saved.copy(bookSourceGroup = "Changed", bookSourceComment = "User"))
            check(!saveValidation(saved, source))
            check(row().bookSourceGroup == "Changed" && row().bookSourceComment == "User")
            dao.delete(source)
            check(!saveValidation(source, result) && !dao.has(key))
        } finally {
            dao.delete(source)
        }
    }

    @Test
    fun scopedReadingRulesKeepConcurrentEditsWhenAnOldRegexTimesOut() {
        val dao = appDb.replaceRuleDao
        val name = "Scoped-${System.nanoTime()}"
        val origin = "https://rules.invalid/$name"
        val original = ReplaceRule(id = -9007199254741200L, name = "Both", scope = name, pattern = "old",
            replacement = "fixed", scopeTitle = true, scopeContent = true, order = -902)
        val body = original.copy(id = original.id - 1, name = "Body", scope = origin,
            scopeTitle = false, pattern = "x", isRegex = false, replacement = "y", order = -903)
        val title = original.copy(id = original.id - 2, name = "Title", scopeContent = false,
            isRegex = false, pattern = "x", replacement = " ", order = -904)
        val excluded = original.copy(id = original.id - 3, excludeScope = name)
        val rules = listOf(original, body, title, excluded)
        val ids = rules.map { it.id }
        check(ids.all { dao.findById(it) == null })
        try {
            dao.insert(*rules.toTypedArray())
            val processor = ContentProcessor.get(name, origin)
            check(ContentProcessor.get(name + "h", origin.drop(1)) !== processor)
            val titles = processor.getTitleReplaceRules().filter { it.id in ids }
            val contents = processor.getContentReplaceRules().filter { it.id in ids }
            check(titles == listOf(title, original) && contents == listOf(body, original))
            check(titles.last() === contents.last())
            check(titles.take(1).applyToReading("x", title = true) == "x")
            val effective = mutableListOf<ReplaceRule>()
            check(contents.take(1).applyToReading("x", title = false, effective = effective) == "y")
            check(effective.single().id == body.id)
            val repaired = original.copy(pattern = "user-edit", timeoutMillisecond = 4500L)
            saveReplacementRule(original, repaired)
            check(!ContentRules.disableTimedOut(titles.last()))
            check(replacementRule(original.id).toString() == repaired.toString())
            val updated = processor.getContentReplaceRules().single { it.id == original.id }
            check(updated.pattern == repaired.pattern)
            dao.upOrder(updated.id, -111)
            dao.upGroup(updated.id, "New group")
            check(ContentRules.disableTimedOut(updated))
            val disabled = replacementRule(original.id)
            check(!disabled.isEnabled && disabled.group == "New group" && disabled.order == -111)
            check(processor.getTitleReplaceRules().none { it.id == original.id })
            check(processor.getContentReplaceRules().none { it.id == original.id })
            check(!ContentRules.disableTimedOut(updated))
            dao.delete(disabled)
            check(!ContentRules.disableTimedOut(updated) && dao.findById(updated.id) == null)
        } finally {
            dao.delete(*rules.toTypedArray())
            ContentRules.invalidate()
        }
    }

    @Test
    fun editDoesNotRestoreDeletedRulesOrRevertOtherManagementChanges() {
        val dao = appDb.replaceRuleDao
        val key = -9007199254740993L
        val group = "CI-${System.nanoTime()}"
        val rule = ReplaceRule(id = key, name = "Old", group = group, pattern = "before")
        check(dao.findById(key) == null)
        try {
            saveReplacementRule(null, rule)
            val initial = replacementRule(key)
            check(initial.order != Int.MIN_VALUE)
            check(runCatching { saveReplacementRule(null, rule.copy(name = "Duplicate")) }.isFailure)
            dao.upOrder(key, -222)
            dao.enable(key, false)
            changeGroup(GroupList.Replace, group, "$group-renamed")
            val edited = initial.copy(name = "Edited", scope = "", excludeScope = "")
            saveReplacementRule(initial, edited)
            val saved = replacementRule(key)
            check(saved.order == -222 && !saved.isEnabled && saved.group == "$group-renamed")
            org.junit.Assert.assertEquals(GSON.toJson(appDb.replaceRuleDao.all), appDb.replacementJson().decodeToString())
            val exported = appDb.exportReplacements(listOf(saved)).decodeToString()
            org.junit.Assert.assertEquals(GSON.toJson(listOf(saved)), exported)
            check(runCatching { appDb.exportReplacements(listOf(initial)) }.isFailure)
            check(saved.name == "Edited" && saved.scope == null && saved.excludeScope == null)
            check(runCatching { saveReplacementRule(initial, edited.copy(name = "Stale")) }.isFailure)
            check(runCatching { saveReplacementRule(saved, saved.copy(pattern = "[")) }.isFailure)
            check(runCatching { deleteReplacementRules(listOf(initial)) }.isFailure)
            check(replacementRule(key).name == "Edited")
            deleteReplacementRules(listOf(saved))
            check(runCatching { saveReplacementRule(saved, edited) }.isFailure)
            check(dao.findById(key) == null)
        } finally {
            dao.delete(rule)
        }
    }

    @Test
    fun dragUpdatesSearchOrderAndStaleSelectionsAreAtomic() {
        val dao = appDb.bookSourceDao
        val url = "https://manage.invalid/${System.nanoTime()}"
        val one = BookSource(bookSourceUrl = url, bookSourceName = "A", customOrder = 12)
        val two = one.copy(bookSourceUrl = "$url/other", bookSourceName = "B", customOrder = 14)
        val search = SearchBook(bookUrl = "$url/book", origin = url, originOrder = one.customOrder)
        fun row() = checkNotNull(dao.getBookSourcePart(url))
        try {
            dao.insert(one, two)
            appDb.searchBookDao.insert(search)
            val first = row()
            val second = checkNotNull(dao.getBookSourcePart(two.bookSourceUrl))
            dao.upGroup(url, "Another")
            editBookSourceGroups(listOf(first), add = "雪")
            check(splitGroups(row().bookSourceGroup.orEmpty()).toSet() == setOf("Another", "雪"))
            reorderBookSources(mapOf(first to 14, second to 12))
            check(row().customOrder == 14 && appDb.searchBookDao.getSearchBook(search.bookUrl)?.originOrder == 14)
            check(runCatching { reorderBookSources(mapOf(first to 18)) }.isFailure)
            dao.update(two.copy(bookSourceName = "Replaced"))
            val stale = listOf(first, second)
            check(runCatching { enableBookSources(stale, false) }.isFailure)
            check(runCatching { deleteBookSelection(stale) }.isFailure)
            check(row().enabled && dao.getBookSourcePart(two.bookSourceUrl)?.bookSourceName == "Replaced")
        } finally {
            appDb.searchBookDao.delete(search)
            dao.delete(one, two)
        }
    }

    @Test
    fun suspendedRssSelectionUsesCurrentGroupsAndRejectsChangedRules() {
        val dao = appDb.rssSourceDao
        val url = "https://rss-manage.invalid/${System.nanoTime()}"
        val source = RssSource(sourceUrl = url, sourceName = "Test", sourceGroup = "Old")
        fun row() = checkNotNull(dao.getByKey(url))
        try {
            dao.insert(source)
            dao.upGroup(url, "New")
            editRssSourceGroups(listOf(source), add = "雪")
            enableRssSources(listOf(source), false)
            check(!row().enabled && splitGroups(row().sourceGroup.orEmpty()).toSet() == setOf("New", "雪"))
            val beforeDrag = row()
            dao.upOrder(url, -77)
            check(runCatching { reorderRssSources(mapOf(beforeDrag to 18)) }.isFailure)
            check(row().customOrder == -77)
            reorderRssSources(mapOf(row() to -88))
            check(row().customOrder == -88 && !row().enabled)
            dao.update(row().copy(ruleContent = "@CSS:main@text"))
            check(runCatching { editRssSourceGroups(listOf(source), remove = "雪") }.isFailure)
            check(runCatching { deleteRssSelection(listOf(source)) }.isFailure)
            check(row().sourceGroup.orEmpty().contains("雪"))
        } finally {
            dao.delete(source)
        }
    }
}
