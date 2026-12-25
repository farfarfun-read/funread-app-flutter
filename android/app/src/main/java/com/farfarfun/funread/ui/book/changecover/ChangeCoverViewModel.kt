package com.farfarfun.funread.ui.book.changecover

import android.app.Application
import android.os.Bundle
import androidx.lifecycle.LiveData
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.CoverCandidates
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.SearchBook
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

class ChangeCoverViewModel(application: Application) : BaseViewModel(application) {
    private lateinit var candidates: CoverCandidates
    private var task: Job? = null
    private val rows = MutableLiveData<List<SearchBook>>()
    private val loading = MutableLiveData(false)
    val items: LiveData<List<SearchBook>> = rows
    val searchStateData: LiveData<Boolean> = loading

    fun initData(arguments: Bundle?) {
        if (::candidates.isInitialized) return
        candidates = CoverCandidates(arguments?.getString("name").orEmpty(), arguments?.getString("author").orEmpty())
        load(refresh = false)
    }

    fun startOrStopSearch() {
        if (task?.isActive == true) {
            task?.cancel()
            loading.value = false
        } else {
            load(refresh = true)
        }
    }

    private fun load(refresh: Boolean) {
        loading.value = true
        task = viewModelScope.launch {
            try {
                candidates.load(refresh).collect { rows.value = it }
            } catch (error: Exception) {
                ensureActive()
                AppLog.put("封面换源搜索出错\n${error.localizedMessage}", error)
            } finally {
                if (coroutineContext[Job] === task) loading.value = false
            }
        }
    }
}
