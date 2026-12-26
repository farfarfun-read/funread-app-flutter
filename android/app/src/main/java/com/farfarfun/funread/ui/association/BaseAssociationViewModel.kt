package com.farfarfun.funread.ui.association

import android.app.Application
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.base.BaseViewModel

abstract class BaseAssociationViewModel(application: Application) : BaseViewModel(application) {
    val successLive = MutableLiveData<Pair<String, String>>()
    val errorLive = MutableLiveData<String>()
}
