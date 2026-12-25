package com.farfarfun.funread.ui.association

import android.app.Application
import android.content.DialogInterface
import android.os.Bundle
import android.view.MenuItem
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.databinding.DialogRecyclerViewBinding
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.widget.dialog.CodeDialog
import com.farfarfun.funread.ui.widget.dialog.WaitDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible

abstract class ImportViewModel<T, Local>(app: Application) : BaseViewModel(app) {
    val errorLiveData = MutableLiveData<String>()
    val successLiveData = MutableLiveData<Int>()
    val allSources = arrayListOf<T>()
    val checkSources = arrayListOf<Local?>()
    val selectStatus = arrayListOf<Boolean>()
    abstract fun importSource(text: String)
    abstract fun importSelect(finally: () -> Unit)
}

abstract class ImportDialog<T, Local>(private val title: Int) :
    BaseDialogFragment(R.layout.dialog_recycler_view) {
    protected abstract val viewModel: ImportViewModel<T, Local>
    internal val binding by viewBinding(DialogRecyclerViewBinding::bind)
    private lateinit var rows: ImportRows
    internal val selected get() = viewModel.selectStatus
    protected abstract fun name(item: T): String?
    protected abstract fun updated(item: T, local: Local): Boolean
    protected open fun initMenu() = Unit

    protected fun editImportGroup(
        item: MenuItem, groups: List<String>, cancel: Int = android.R.string.cancel,
        save: (String, Boolean) -> Unit
    ) {
        TextPrompt(
            R.string.diy_edit_source_group, getString(R.string.group_name),
            options = groups, customGroup = true, cancel = cancel
        ) { name, append ->
            save(name, append)
            item.title = if (name.isBlank()) getString(R.string.diy_source_group)
            else (if (append) "+" else "") + getString(R.string.diy_edit_source_group_title, name)
        }.show(this)
    }

    internal fun label(index: Int): Pair<String, String> {
        val item = viewModel.allSources[index]
        val local = viewModel.checkSources[index]
        val state = when {
            local == null -> "新增"
            updated(item, local) -> "更新"
            else -> "已有"
        }
        return name(item).orEmpty() to state
    }

    internal fun open(index: Int) {
        val source = viewModel.allSources[index]
        showDialogFragment(CodeDialog(GSON.toJson(source), disableEdit = false, requestId = index.toString()))
    }

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        if (arguments?.getBoolean("finishOnDismiss") == true) activity?.finish()
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        binding.toolBar.setBackgroundColor(primaryColor)
        binding.toolBar.setTitle(title)
        binding.rotateLoading.visible()
        initMenu()
        rows = ImportRows.attach(this)
        binding.tvCancel.visible()
        binding.tvCancel.setOnClickListener { dismissAllowingStateLoss() }
        binding.tvOk.visible()
        binding.tvOk.setOnClickListener {
            val waitDialog = WaitDialog(requireContext())
            waitDialog.show()
            viewModel.importSelect {
                waitDialog.dismiss()
                dismissAllowingStateLoss()
            }
        }
        binding.tvFooterLeft.visible()
        binding.tvFooterLeft.setOnClickListener {
            selected.fill(!selected.all { it })
            refresh()
        }
        viewModel.errorLiveData.observe(viewLifecycleOwner) {
            binding.rotateLoading.gone()
            binding.tvMsg.text = it
            binding.tvMsg.visible()
        }
        viewModel.successLiveData.observe(viewLifecycleOwner) {
            binding.rotateLoading.gone()
            if (it > 0) {
                refresh()
            } else {
                binding.tvMsg.setText(R.string.wrong_format)
                binding.tvMsg.visible()
            }
        }
        val source = arguments?.getString("source")
        if (source.isNullOrEmpty()) dismiss()
        else if (viewModel.successLiveData.value == null) viewModel.importSource(source)
    }

    internal fun toggle(index: Int) {
        selected[index] = !selected[index]
        refresh(index)
    }

    protected fun refresh(index: Int? = null) {
        val count = selected.count { it }
        val label = if (count == selected.size) R.string.select_cancel_count else R.string.select_all_count
        binding.tvFooterLeft.text = getString(label, count, viewModel.allSources.size)
        rows.refresh(index)
    }
}
