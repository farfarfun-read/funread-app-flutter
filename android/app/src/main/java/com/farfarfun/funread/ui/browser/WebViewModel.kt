package com.farfarfun.funread.ui.browser

import android.app.Application
import android.content.Intent
import android.util.Base64
import android.webkit.URLUtil
import android.webkit.WebView
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppConst.imagePathKey
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.api.BrowserPage
import com.farfarfun.funread.help.http.newCallResponseBody
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.api.SourceVerification
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.openOutputStream
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.toastOnUi
import java.util.Date

class WebViewModel(application: Application) : BaseViewModel(application) {
    private var page: BrowserPage? = null
    private var generation = 0
    private var verificationId: String? = null
    private var verifying = false
    private var refetch = true
    val baseUrl get() = page?.url.orEmpty()
    var sourceOrigin = ""
        private set
    var sourceName = ""
        private set
    var sourceVerificationEnable = false
        private set

    internal fun initData(intent: Intent, success: (BrowserPage) -> Unit) {
        val current = ++generation
        val input = intent.getStringExtra("url")
        val origin = intent.getStringExtra("sourceOrigin").orEmpty()
        val type = intent.getIntExtra("sourceType", SourceType.book)
        sourceName = intent.getStringExtra("sourceName").orEmpty()
        sourceOrigin = origin
        verificationId = intent.getStringExtra("verificationId")
        sourceVerificationEnable = intent.getBooleanExtra("sourceVerificationEnable", false)
        refetch = intent.getBooleanExtra("refetchAfterSuccess", true)
        verifying = false
        page = null
        execute { BrowserPage.load(input, origin, type) }.onSuccess {
            if (generation != current) return@onSuccess
            page = it
            success(it)
        }.onError {
            if (generation != current) return@onError
            context.toastOnUi("error\n${it.localizedMessage}")
            it.printOnDebug()
        }
    }

    fun saveImage(webPic: String?, path: String) {
        webPic ?: return
        execute {
            val fileName = "${AppConst.fileNameFormat.format(Date(System.currentTimeMillis()))}.jpg"
            webData2bitmap(webPic)?.let { byteArray ->
                val fileDoc = FileDoc.fromDir(path)
                val picFile = fileDoc.createFileIfNotExist(fileName)
                picFile.openOutputStream().getOrThrow().use {
                    it.write(byteArray)
                }
            } ?: throw Throwable("NULL")
        }.onError {
            ACache.get().remove(imagePathKey)
            context.toastOnUi("保存图片失败:${it.localizedMessage}")
        }.onSuccess {
            context.toastOnUi("保存成功")
        }
    }

    private suspend fun webData2bitmap(data: String): ByteArray? {
        return if (URLUtil.isValidUrl(data)) {
            okHttpClient.newCallResponseBody {
                url(data)
            }.bytes()
        } else {
            Base64.decode(data.split(",").toTypedArray()[1], Base64.DEFAULT)
        }
    }

    fun saveVerificationResult(webView: WebView, success: () -> Unit) {
        if (!sourceVerificationEnable) return success()
        val current = page ?: return
        if (verifying) return
        verifying = true
        fun verify(dom: String?) {
            if (page !== current) return
            execute { current.verification(dom) }.onSuccess {
                if (page !== current) return@onSuccess
                SourceVerification.answer(verificationId, it)
                success()
            }.onError {
                if (page !== current) return@onError
                verifying = false
                context.toastOnUi(it.localizedMessage.orEmpty())
            }
        }
        if (refetch) verify(null)
        else webView.evaluateJavascript("document.documentElement.outerHTML") { verify(it.orEmpty()) }
    }

    fun close() {
        generation++
        page = null
        SourceVerification.answer(verificationId, "")
        verificationId = null
        sourceOrigin = ""
    }

    override fun onCleared() {
        close()
        super.onCleared()
    }

    fun changeSource(delete: Boolean, done: () -> Unit) {
        val current = page ?: return
        execute { current.changeSource(delete) }.onSuccess {
            if (page === current) done()
        }.onError {
            if (page === current) context.toastOnUi(it.localizedMessage.orEmpty())
        }
    }
}
