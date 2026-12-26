package com.farfarfun.funread.ui.main.bookshelf.style1

import androidx.core.os.bundleOf
import com.farfarfun.funread.ui.main.bookshelf.ShelfHost

class BookshelfFragment1() : ShelfHost(folders = false) {
    constructor(position: Int) : this() {
        arguments = bundleOf("position" to position)
    }
}
