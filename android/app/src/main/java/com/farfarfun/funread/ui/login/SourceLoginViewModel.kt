package com.farfarfun.funread.ui.login

import android.app.Application
import android.content.Intent
import com.farfarfun.funread.api.loginSource
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.BaseSource

class SourceLoginViewModel(application: Application) : BaseViewModel(application) {
    var source: BaseSource? = null
        private set
    var headerMap: Map<String, String> = emptyMap()
        private set
    private var request = 0

    fun initData(intent: Intent, success: (bookSource: BaseSource) -> Unit, error: () -> Unit) {
        val current = ++request
        execute {
            loginSource(intent.getStringExtra("type"), intent.getStringExtra("key"))
        }.onSuccess { (row, headers) ->
            if (current != request) return@onSuccess
            source = row
            headerMap = headers
            success(row)
        }.onError {
            if (current != request) return@onError
            error()
            AppLog.put("登录 UI 初始化失败\n$it", it, true)
        }
    }
}
