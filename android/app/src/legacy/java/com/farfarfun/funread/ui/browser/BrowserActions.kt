package com.farfarfun.funread.ui.browser

import com.farfarfun.funread.ui.widget.TitleBar

internal const val flutterBrowserActions = false

internal fun WebViewActivity.attachBrowserActions(bar: TitleBar, title: String) {
    bar.title = title
    bar.subtitle = intent.getStringExtra("sourceName")
}

internal fun WebViewActivity.updateBrowserTitle(bar: TitleBar, title: String?) {
    bar.title = title
}
