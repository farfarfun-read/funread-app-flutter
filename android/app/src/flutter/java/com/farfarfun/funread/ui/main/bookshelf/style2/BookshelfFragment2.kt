package com.farfarfun.funread.ui.main.bookshelf.style2

import androidx.core.os.bundleOf
import com.farfarfun.funread.ui.main.bookshelf.ShelfHost

class BookshelfFragment2() : ShelfHost(folders = true) {
    constructor(position: Int) : this() {
        arguments = bundleOf("position" to position)
    }
}
