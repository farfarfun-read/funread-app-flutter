package com.farfarfun.funread.ui.association

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import androidx.core.os.bundleOf
import androidx.fragment.app.viewModels
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.ViewModel
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ImportOptions
import com.farfarfun.funread.api.ImportRow
import com.farfarfun.funread.api.RuleImports
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.dialog.CodeDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class ImportViewModel<T : Any, L : Any>(
    private val rules: RuleImports<T, L>, source: String
) : ViewModel() {
    val changed = MutableLiveData<Int?>()
    var rows = mutableListOf<ImportRow<T, L>>()
        private set
    var group = ""
    var append = false
    var busy = false
        private set
    var saved = false
        private set
    var error: String? = null
        private set

    init {
        submit { rows = withContext(IO) { rules.load(source).toMutableList() } }
    }

    private fun submit(index: Int? = null, block: suspend () -> Unit) {
        if (busy || saved) return
        busy = true
        error = null
        changed.value = null
        viewModelScope.launch {
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = "ImportError:${e.localizedMessage}"
            } finally {
                busy = false
                changed.value = index
            }
        }
    }

    fun edit(index: Int, code: String) {
        val old = rows.getOrNull(index) ?: return
        submit(index) { rows[index] = withContext(IO) { rules.edit(old, code) } }
    }

    fun save() {
        if (rows.isEmpty()) return
        val options = ImportOptions(group, append)
        submit {
            withContext(IO) { rules.save(rows, options) }
            saved = true
        }
    }

    fun select(state: String?) {
        if (busy) return
        val matching = if (state == null) rows else rows.filter { it.state == state }
        val selected = !matching.all { it.selected }
        matching.forEach { it.selected = selected }
        changed.value = null
    }
}

abstract class ImportDialog<T : Any, L : Any> internal constructor(
    internal val title: Int, internal val rules: RuleImports<T, L>
) : ImportRows(), CodeDialog.Callback {
    internal val model by viewModels<ImportViewModel<T, L>> {
        viewModelFactory {
            initializer { ImportViewModel(rules, requireArguments().getString("source").orEmpty()) }
        }
    }

    protected fun initSource(source: String, finish: Boolean) {
        arguments = bundleOf("source" to source, "finishOnDismiss" to finish)
    }

    internal val book get() = title == R.string.import_book_source
    internal val source get() = rules.sources != null
    internal val groupLabel: String get() = if (model.group.isBlank()) getString(R.string.diy_source_group)
        else (if (model.append) "+" else "") + getString(R.string.diy_edit_source_group_title, model.group)
    internal val countLabel: String get() {
        val size = model.rows.size
        val count = model.rows.count { it.selected }
        return getString(if (count == size) R.string.select_cancel_count else R.string.select_all_count, count, size)
    }
    internal val message get() = model.error ?: if (!model.busy && model.rows.isEmpty()) getString(R.string.wrong_format) else null

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        if (arguments?.getBoolean("finishOnDismiss") == true) activity?.finish()
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (arguments?.getString("source").isNullOrEmpty()) {
            dismissAllowingStateLoss()
            return
        }
        super.onFragmentCreated(view, savedInstanceState)
        model.changed.observe(viewLifecycleOwner) {
            isCancelable = !model.busy || model.rows.isEmpty()
            if (model.saved) dismissAllowingStateLoss() else render(it)
        }
    }

    internal fun toggle(index: Int) {
        if (model.busy) return
        val row = model.rows.getOrNull(index) ?: return
        row.selected = !row.selected
        render(index)
    }

    internal fun open(index: Int) {
        if (model.busy) return
        val item = model.rows.getOrNull(index)?.item ?: return
        showDialogFragment(CodeDialog(GSON.toJson(item), disableEdit = false, requestId = index.toString()))
    }

    override fun onCodeSave(code: String, requestId: String?) {
        requestId?.toIntOrNull()?.let { model.edit(it, code) }
    }

    internal fun action(key: String) {
        if (key == "cancel" && isCancelable) return dismissAllowingStateLoss()
        if (model.busy) return
        when (key) {
            "ok" -> model.save()
            "all" -> model.select(null)
            "new" -> if (book) model.select("新增")
            "updated" -> if (book) model.select("更新")
            "group" -> editGroup()
            "name" -> if (source) putPrefBoolean(PreferKey.importKeepName, !AppConfig.importKeepName)
            "keepGroup" -> if (source) putPrefBoolean(PreferKey.importKeepGroup, !AppConfig.importKeepGroup)
            "enabled" -> if (source) AppConfig.importKeepEnable = !AppConfig.importKeepEnable
        }
        if (key == "name" || key == "keepGroup" || key == "enabled") render(null)
    }

    private fun editGroup() {
        val groups = rules.groups ?: return
        viewLifecycleOwner.lifecycleScope.launch {
            val choices = try {
                withContext(IO) { groups() }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                toastOnUi(e.localizedMessage.orEmpty())
                return@launch
            }
            if (model.busy || childFragmentManager.isStateSaved) return@launch
            TextPrompt(
                R.string.diy_edit_source_group, getString(R.string.group_name), model.group,
                options = choices, customGroup = true,
                cancel = if (source) android.R.string.cancel else R.string.no
            ) { name, append ->
                model.group = name
                model.append = append
                render(null)
            }.show(this@ImportDialog)
        }
    }
}
