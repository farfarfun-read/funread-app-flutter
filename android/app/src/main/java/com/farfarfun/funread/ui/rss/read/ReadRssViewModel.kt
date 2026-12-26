package com.farfarfun.funread.ui.rss.read

import android.app.Application
import android.content.Intent
import android.net.Uri
import android.util.Base64
import android.webkit.URLUtil
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.RssDocument
import com.farfarfun.funread.api.RssReading
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppConst.imagePathKey
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.api.RssFavoritesApi
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.TTS
import com.farfarfun.funread.help.http.newCallResponseBody
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.writeBytes
import kotlinx.coroutines.Dispatchers.IO
import java.util.Date


class ReadRssViewModel(application: Application) : BaseViewModel(application) {
    private val opening = SourceRequests()
    private val loading = SourceRequests()
    @Volatile private var reading: RssReading? = null
    val rssSource get() = reading?.source
    val rssArticle get() = reading?.takeUnless { it.single }?.article
    val page get() = reading?.article
    var tts: TTS? = null
    internal val document = MutableLiveData<RssDocument?>()
    private val favoriteWrites = IO.limitedParallelism(1)
    var isFavorite = false
        private set
    val upTtsMenuData = MutableLiveData<Boolean>()
    val upStarMenuData = MutableLiveData<Boolean>()
    val headerMap get() = reading?.headers.orEmpty()

    fun initData(intent: Intent) {
        opening.cancel()
        loading.cancel()
        reading = null
        document.value = null
        isFavorite = false
        upStarMenuData.value = true
        val origin = intent.getStringExtra("origin") ?: return
        val link = intent.getStringExtra("link")
        val key = intent.getStringExtra("sourceUrl")
        opening.start(viewModelScope, {
            RssReading.open(origin, link, key)
        }) { result ->
            result.onSuccess {
                reading = it
                isFavorite = it.favorite
                upStarMenuData.value = true
                display(it, refresh = false)
            }.onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }

    private fun display(selected: RssReading, refresh: Boolean) {
        loading.start(viewModelScope, { selected.document(refresh) }) { result ->
            if (reading === selected) document.value = result.getOrElse {
                RssDocument.Html("加载正文失败\n${it.stackTraceToString()}")
            }
        }
    }

    fun refresh(reload: () -> Unit) {
        val selected = reading ?: return
        if (selected.source?.ruleContent.isNullOrBlank()) reload()
        else display(selected, refresh = true)
    }

    private fun changeFavorite(action: (RssArticle) -> Boolean) {
        val selected = reading?.takeUnless { it.single } ?: return
        executeLazy(context = favoriteWrites) { selected.changeFavorite(action) }.onSuccess {
            if (reading === selected) {
                isFavorite = it
                upStarMenuData.value = true
            }
        }.onError {
            if (reading === selected) context.toastOnUi(it.localizedMessage ?: it.toString())
        }.start()
    }

    fun addFavorite() = changeFavorite {
        RssFavoritesApi.add(it)
        true
    }

    fun updateFavorite(title: String?, group: String?) = changeFavorite {
        RssFavoritesApi.edit(it, title, group)
    }

    fun delFavorite() = changeFavorite {
        RssFavoritesApi.delete(it.origin, it.link)
        false
    }

    fun saveImage(webPic: String?, uri: Uri) {
        webPic ?: return
        execute {
            val fileName = "${AppConst.fileNameFormat.format(Date(System.currentTimeMillis()))}.jpg"
            val byteArray = webData2bitmap(webPic) ?: throw NoStackTraceException("NULL")
            uri.writeBytes(context, fileName, byteArray)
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

    fun clHtml(content: String) = RssHtml.render(content, rssSource?.style)

    @Synchronized
    fun readAloud(text: String) {
        if (tts == null) {
            tts = TTS().apply {
                setSpeakStateListener(object : TTS.SpeakStateListener {
                    override fun onStart() {
                        upTtsMenuData.postValue(true)
                    }

                    override fun onDone() {
                        upTtsMenuData.postValue(false)
                    }
                })
            }
        }
        tts?.speak(text)
    }

    override fun onCleared() {
        super.onCleared()
        tts?.clearTts()
    }

}
