package com.farfarfun.funread.ui.book.search

import android.os.Bundle
import android.view.View
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.flowWithLifecycle
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.enabledSourceGroups
import com.farfarfun.funread.api.searchScopeRows
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

class SearchScopeDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    interface Callback {
        fun onSearchScopeOk(searchScope: SearchScope)
    }

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.8f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("searchScope") {
        private var job: Job? = null
        private var answered = false
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.search_scope, "group" to R.string.group,
            "source" to R.string.book_source, "all" to R.string.all_source, "filter" to R.string.screen
        )
        override fun settings() = mapOf("foreground" to primaryTextColor)

        override suspend fun handle(call: MethodCall): Any? {
            val host = requireParentFragment() as SearchScopeDialog
            if (answered) return null
            when (call.method) {
                "groups" -> return enabledSourceGroups().first()
                "query" -> {
                    job?.cancel()
                    val query = call.argument<String>("query") ?: return null
                    val request = call.argument<Int>("request") ?: return null
                    job = viewLifecycleOwner.lifecycleScope.launch {
                        searchScopeRows(query).map { data ->
                            data.map {
                                mapOf("name" to it.bookSourceName, "key" to SearchScope(it).toString(),
                                    "url" to it.bookSourceUrl)
                            }
                        }.catch {
                            AppLog.put("多分组/书源界面更新书源出错", it)
                        }.flowOn(IO).flowWithLifecycle(viewLifecycleOwner.lifecycle, Lifecycle.State.STARTED)
                            .conflate().collect { rows ->
                                if (answered) return@collect
                                channel.invokeMethod("sources", mapOf(
                                    "request" to request, "query" to query, "items" to rows
                                ))
                                delay(500)
                            }
                    }
                }
                "cancel", "ok" -> {
                    answered = true
                    job?.cancel()
                    if (call.method == "ok") {
                        val scope = call.argument<List<String>>("groups")?.let { SearchScope(it) }
                            ?: SearchScope(call.argument<String>("source").orEmpty())
                        val callback = host.parentFragment as? Callback ?: requireActivity() as Callback
                        callback.onSearchScopeOk(scope)
                    }
                    host.dismiss()
                }
                else -> error("Unknown search scope action")
            }
            return null
        }
    }
}
