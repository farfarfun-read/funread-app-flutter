package com.farfarfun.funread.ui.browser

import androidx.appcompat.app.AppCompatActivity
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.ui.widget.TitleBar

internal const val flutterBrowserActions = false

internal fun AppCompatActivity.attachBrowserActions(bar: TitleBar, title: String?) {
    bar.title = title
    if (this is WebViewActivity) bar.subtitle = intent.getStringExtra("sourceName")
}

internal fun AppCompatActivity.updateBrowserTitle(bar: TitleBar, title: String?) {
    bar.title = title
}

internal fun ReadRssActivity.updateArticleStar(visible: Boolean, saved: Boolean) = Unit

internal fun ReadRssActivity.updateBrowserSpeech(playing: Boolean) = Unit
internal fun AppCompatActivity.showBrowserMenu() = Unit
