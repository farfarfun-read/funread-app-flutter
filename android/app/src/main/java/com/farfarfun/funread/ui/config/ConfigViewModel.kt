package com.farfarfun.funread.ui.config

import com.farfarfun.funread.appCtx
import android.app.Application
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.MaintenanceApi
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.utils.restart
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.delay

class ConfigViewModel(application: Application) : BaseViewModel(application) {

    fun upWebDavConfig() {
        execute {
            AppWebDav.upConfig()
        }
    }

    fun clearCache() {
        execute {
            MaintenanceApi.clearCache()
        }.onSuccess {
            context.toastOnUi(R.string.clear_cache_success)
        }.onError {
            context.toastOnUi(R.string.error)
        }
    }

    fun clearWebViewData() {
        execute {
            MaintenanceApi.clearWebViewData()
            context.toastOnUi(R.string.clear_webview_data_success)
            delay(3000)
            appCtx.restart()
        }.onError {
            context.toastOnUi(R.string.error)
        }
    }

    fun shrinkDatabase() {
        execute {
            MaintenanceApi.shrinkDatabase()
        }.onSuccess {
            context.toastOnUi(R.string.success)
        }.onError {
            context.toastOnUi(R.string.error)
        }
    }

}
