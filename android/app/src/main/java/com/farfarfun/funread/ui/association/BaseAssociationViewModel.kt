package com.farfarfun.funread.ui.association

import android.app.Application
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.jsonPath

abstract class BaseAssociationViewModel(application: Application) : BaseViewModel(application) {

    val successLive = MutableLiveData<Pair<String, String>>()
    val errorLive = MutableLiveData<String>()

    fun importJson(uri: Uri) {
        val map = uri.inputStream(context).getOrThrow().use {
            jsonPath.parse(it).read<Map<String, *>>("$[0]")
        } ?: uri.inputStream(context).getOrThrow().use {
            jsonPath.parse(it).read("$")
        }

        val kind = importKind(map.keys)
        if (kind.isEmpty()) errorLive.postValue("格式不对")
        else successLive.postValue(kind to uri.toString())
    }

}
