package com.farfarfun.funread.ui.book.search

import com.farfarfun.funread.appCtx
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.help.config.AppConfig

class SearchScope(scope: String) {
    // Identity distinguishes two separate choices of the same scope.
    internal class Selection(val value: String)

    @Volatile
    internal var selection = Selection(scope)
        private set

    constructor(groups: List<String>) : this(groups.joinToString(","))

    constructor(source: BookSource) : this(
        "${source.bookSourceName.replace(":", "")}::${source.bookSourceUrl}"
    )

    constructor(source: BookSourcePart) : this(
        "${source.bookSourceName.replace(":", "")}::${source.bookSourceUrl}"
    )

    override fun toString() = selection.value

    val stateLiveData = MutableLiveData(scope)

    @Synchronized
    fun update(scope: String, postValue: Boolean = true) {
        selection = Selection(scope)
        save()
        if (postValue) stateLiveData.postValue(scope)
    }

    fun update(groups: List<String>) = update(groups.joinToString(","))

    fun update(source: BookSource) = update(SearchScope(source).toString())

    fun isSource() = "::" in selection.value
    fun isAll() = selection.value.isEmpty()

    val display: String
        get() = selection.value.substringBefore("::").ifEmpty { appCtx.getString(R.string.all_source) }

    val displayNames: List<String>
        get() = scopeNames(selection.value)

    @Synchronized
    fun remove(scope: String) {
        if (isSource()) update("") else update(displayNames.filterNot { it == scope })
    }

    // The running search already uses the resolved list. Re-submitting would count the word twice.
    @Synchronized
    internal fun normalize(before: Selection, resolved: String): Selection {
        if (selection !== before || before.value == resolved) return before
        selection = Selection(resolved)
        if (AppConfig.searchScope == before.value) save()
        return selection
    }

    @Synchronized
    fun save() {
        val value = selection.value
        AppConfig.searchScope = value
        AppConfig.searchGroup = if ("::" in value || "," in value) "" else value
    }
}
