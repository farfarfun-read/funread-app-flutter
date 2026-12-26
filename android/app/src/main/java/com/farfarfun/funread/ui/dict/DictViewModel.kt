package com.farfarfun.funread.ui.dict

import android.app.Application
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.enabledDictionaries
import com.farfarfun.funread.api.lookupDictionary
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.help.coroutine.Coroutine

class DictViewModel(application: Application) : BaseViewModel(application) {

    private var dictJob: Coroutine<String>? = null

    fun initData(onSuccess: (List<DictRule>) -> Unit) {
        execute {
            enabledDictionaries()
        }.onSuccess {
            onSuccess.invoke(it)
        }
    }

    fun dict(
        dictRule: DictRule,
        word: String,
        onFinally: (String) -> Unit
    ) {
        dictJob?.cancel()
        dictJob = execute {
            lookupDictionary(dictRule, word)
        }.onSuccess {
            onFinally.invoke(it)
        }.onError {
            onFinally.invoke(it.localizedMessage ?: "ERROR")
        }
    }


}