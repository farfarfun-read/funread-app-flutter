package com.farfarfun.funread.ui.rss.article

import android.content.Context
import androidx.viewbinding.ViewBinding
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.data.entities.RssArticle


abstract class BaseRssArticlesAdapter<VB : ViewBinding>(context: Context, val callBack: CallBack) :
    RecyclerAdapter<RssArticle, VB>(context) {

    interface CallBack {
        val isGridLayout: Boolean
        fun readRss(rssArticle: RssArticle)
    }
}