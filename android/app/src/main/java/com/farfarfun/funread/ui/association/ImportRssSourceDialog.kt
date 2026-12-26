package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.api.rssImports
import com.farfarfun.funread.data.entities.RssSource

class ImportRssSourceDialog() : ImportDialog<RssSource, RssSource>(R.string.import_rss_source, rssImports) {
    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        initSource(source, finishOnDismiss)
    }
}
