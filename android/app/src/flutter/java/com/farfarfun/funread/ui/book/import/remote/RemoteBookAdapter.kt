package com.farfarfun.funread.ui.book.import.remote

import com.farfarfun.funread.databinding.ActivityImportBookBinding
import com.farfarfun.funread.ui.book.import.BookFileRows
import com.farfarfun.funread.ui.book.import.attachFiles
import com.farfarfun.funread.model.remote.RemoteBook

class RemoteBookAdapter : BookFileRows<RemoteBook>() {
    companion object {
        fun attach(host: RemoteBookActivity, binding: ActivityImportBookBinding) =
            attachFiles(host, binding, ::RemoteBookAdapter)
    }

    private val host get() = requireActivity() as CallBack
    override fun updateCount() = host.upCountView()
    override fun folder(item: RemoteBook) = item.isDir
    override fun shelved(item: RemoteBook) = item.isOnBookShelf
    override fun fields(item: RemoteBook) =
        details(item.filename, item.contentType, item.size, item.lastModify) + ("reimport" to item.isOnBookShelf)
    override fun open(item: RemoteBook) {
        if (item.isDir) host.openDir(item) else host.startRead(item)
    }
    override fun reimport(item: RemoteBook) = host.addToBookShelfAgain(item)

    interface CallBack {
        fun openDir(remoteBook: RemoteBook)
        fun upCountView()
        fun startRead(remoteBook: RemoteBook)
        fun addToBookShelfAgain(remoteBook: RemoteBook)
    }
}
