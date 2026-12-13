package com.farfarfun.funread.ui.rss.read

import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.ui.association.AddToBookshelfDialog
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.utils.showDialogFragment

@Suppress("unused")
class RssJsExtensions(private val activity: ReadRssActivity) : JsExtensions {

    override fun getSource(): BaseSource? {
        return activity.getSource()
    }

    fun searchBook(key: String) {
        SearchActivity.start(activity, key)
    }

    fun addBook(bookUrl: String) {
        activity.showDialogFragment(AddToBookshelfDialog(bookUrl))
    }

}
