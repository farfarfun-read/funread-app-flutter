package com.farfarfun.funread.help.source

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.api.SourceVerification
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.ui.association.VerificationCodeActivity
import com.farfarfun.funread.ui.browser.WebViewActivity
import com.farfarfun.funread.utils.isMainThread
import com.farfarfun.funread.utils.startActivity
import com.script.rhino.rhinoContextOrNull
import kotlin.coroutines.EmptyCoroutineContext

object SourceVerificationHelp {
    fun getVerificationResult(
        source: BaseSource?, url: String, title: String, useBrowser: Boolean, refetchAfterSuccess: Boolean = true
    ): String {
        source ?: throw NoStackTraceException("getVerificationResult parameter source cannot be null")
        require(url.length < 64 * 1024) { "getVerificationResult parameter url too long" }
        check(!isMainThread) { "getVerificationResult must be called on a background thread" }
        val context = rhinoContextOrNull?.coroutineContext ?: EmptyCoroutineContext
        return SourceVerification.await(source.getKey(), context) { id ->
            if (useBrowser) startBrowser(source, url, title, true, refetchAfterSuccess, id)
            else appCtx.startActivity<VerificationCodeActivity> {
                putExtra("imageUrl", url)
                putExtra("sourceOrigin", source.getKey())
                putExtra("sourceName", source.getTag())
                putExtra("sourceType", source.getSourceType())
                putExtra("verificationId", id)
            }
        }
    }

    fun startBrowser(
        source: BaseSource?, url: String, title: String, saveResult: Boolean? = false,
        refetchAfterSuccess: Boolean? = true, verificationId: String? = null
    ) {
        source ?: throw NoStackTraceException("startBrowser parameter source cannot be null")
        require(url.length < 64 * 1024) { "startBrowser parameter url too long" }
        appCtx.startActivity<WebViewActivity> {
            putExtra("title", title)
            putExtra("url", url)
            putExtra("sourceOrigin", source.getKey())
            putExtra("sourceName", source.getTag())
            putExtra("sourceType", source.getSourceType())
            putExtra("sourceVerificationEnable", saveResult)
            putExtra("refetchAfterSuccess", refetchAfterSuccess)
            putExtra("verificationId", verificationId)
        }
    }

    fun checkResult(sourceKey: String) = SourceVerification.cancel(sourceKey)
    fun getResult(sourceKey: String): String? = SourceVerification.result(sourceKey)
    fun clearResult(sourceKey: String) = SourceVerification.cancel(sourceKey)
}
