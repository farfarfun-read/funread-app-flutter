package com.farfarfun.funread.ui.book.import.local

import com.farfarfun.funread.databinding.ActivityImportBookBinding
import com.farfarfun.funread.ui.book.import.BookFileRows
import com.farfarfun.funread.ui.book.import.attachFiles
import com.farfarfun.funread.utils.FileDoc

class ImportBookAdapter : BookFileRows<ImportBook>() {
    companion object {
        fun attach(host: ImportBookActivity, binding: ActivityImportBookBinding) =
            attachFiles(host, binding, ::ImportBookAdapter)
    }

    private val host get() = requireActivity() as CallBack
    override fun updateCount() = host.upCountView()
    override fun folder(item: ImportBook) = item.isDir
    override fun shelved(item: ImportBook) = item.isOnBookShelf
    override fun fields(item: ImportBook) =
        details(item.name, item.name.substringAfterLast("."), item.size, item.lastModified)
    override fun open(item: ImportBook) {
        if (item.isDir) host.nextDoc(item.file) else host.startRead(item.file)
    }

    interface CallBack {
        fun nextDoc(fileDoc: FileDoc)
        fun upCountView()
        fun startRead(fileDoc: FileDoc)
    }

}
