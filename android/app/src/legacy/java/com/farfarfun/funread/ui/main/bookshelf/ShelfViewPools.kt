package com.farfarfun.funread.ui.main.bookshelf

import androidx.lifecycle.ViewModel
import androidx.recyclerview.widget.RecyclerView.RecycledViewPool

internal class ShelfViewPools : ViewModel() {
    val list by lazy { RecycledViewPool().apply { setMaxRecycledViews(0, 30) } }
    val grid by lazy { RecycledViewPool().apply { setMaxRecycledViews(0, 100) } }
}
