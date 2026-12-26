package com.farfarfun.funread.ui.book.import.remote

import android.app.Application
import com.farfarfun.funread.api.importServers
import com.farfarfun.funread.api.removeImportServer
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.utils.toastOnUi

class ServersViewModel(application: Application) : BaseViewModel(application) {
    val servers = importServers()

    fun delete(server: Server) {
        executeLazy { removeImportServer(server) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }
}
