package com.farfarfun.funread.ui.rss.read

import android.content.Context
import android.view.View
import android.webkit.WebView

class VisibleWebView(context: Context) : WebView(context) {
    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(View.VISIBLE)
    }

}