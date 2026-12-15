package com.farfarfun.funread.ui.association

import android.view.MenuItem
import android.view.ViewGroup
import androidx.annotation.LayoutRes
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.setLayout

abstract class SourcePrompt(@LayoutRes layout: Int) : BaseDialogFragment(layout),
    Toolbar.OnMenuItemClickListener {

    private val model by viewModels<BaseViewModel>()
    protected val sourceName get() = arguments?.getString("sourceName").orEmpty()
    internal val deleteMessage get() = getString(R.string.sure_del) + "\n" + sourceName

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    protected fun initMenu(toolbar: Toolbar, menu: Int) {
        toolbar.setOnMenuItemClickListener(this)
        toolbar.inflateMenu(menu)
        toolbar.menu.applyTint(requireContext())
        toolbar.setBackgroundColor(primaryColor)
        toolbar.subtitle = sourceName
    }

    override fun onMenuItemClick(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_disable_source -> changeSource { key, type -> SourceHelp.enableSource(key, type, false) }
            R.id.menu_delete_source -> confirmDeleteSource()
        }
        return false
    }

    internal fun deleteSource() = changeSource(SourceHelp::deleteSource)

    private fun changeSource(action: (String, Int) -> Unit) {
        if (dialog?.isShowing != true) return
        val key = requireArguments().getString("sourceOrigin").orEmpty()
        val type = requireArguments().getInt("sourceType", SourceType.book)
        model.execute { action(key, type) }.onSuccess { dismiss() }
    }
}
