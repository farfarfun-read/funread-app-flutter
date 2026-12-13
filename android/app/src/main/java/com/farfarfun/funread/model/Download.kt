package com.farfarfun.funread.model

import android.content.Context
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.service.DownloadService
import com.farfarfun.funread.utils.startService

object Download {


    fun start(context: Context, url: String, fileName: String) {
        context.startService<DownloadService> {
            action = IntentAction.start
            putExtra("url", url)
            putExtra("fileName", fileName)
        }
    }

}