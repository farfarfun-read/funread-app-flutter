package com.farfarfun.funread.ui.association

import android.os.Bundle
import android.view.ViewGroup
import androidx.annotation.LayoutRes
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.SourceRegistry
import com.farfarfun.funread.api.requireCurrentSource
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

abstract class SourcePrompt(@LayoutRes layout: Int) : BaseDialogFragment(layout) {
    internal val sourceName get() = arguments?.getString("sourceName").orEmpty()
    internal val deleteMessage get() = getString(R.string.sure_del) + "\n" + sourceName
    private val key get() = arguments?.getString("sourceOrigin").orEmpty()
    private val type get() = arguments?.getInt("sourceType", SourceType.book) ?: SourceType.book
    private val source by lazy {
        val origin = key
        val kind = type
        lifecycleScope.async(IO) { runCatching { SourceRegistry.getSource(origin, kind) } }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        source.start()
    }

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    internal fun sourceAction(id: Int) {
        when (id) {
            R.id.menu_disable_source -> changeSource(false)
            R.id.menu_delete_source -> confirmDeleteSource()
        }
    }

    internal fun deleteSource() = changeSource(true)

    private fun changeSource(delete: Boolean) {
        if (dialog?.isShowing != true) return
        val name = sourceName
        val origin = key
        val kind = type
        lifecycleScope.launch {
            try {
                val snapshot = checkNotNull(source.await().getOrThrow()) { "来源不存在" }
                check(snapshot.getTag() == name) { "来源已变更，请重新打开" }
                withContext(IO) {
                    SourceRegistry.change(origin, kind, delete) { snapshot.requireCurrentSource() }
                }
                dismiss()
            } catch (error: Exception) {
                ensureActive()
                context?.toastOnUi(error.localizedMessage.orEmpty())
            }
        }
    }
}
