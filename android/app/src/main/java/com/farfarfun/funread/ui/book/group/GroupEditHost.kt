package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.EditorCover
import com.farfarfun.funread.api.isUserGroupId
import com.farfarfun.funread.api.removeShelfGroup
import com.farfarfun.funread.api.saveGroupEdit
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

abstract class GroupEditHost : BaseDialogFragment(adaptationSoftKeyboard = true) {
    private var saving = false
    @Suppress("DEPRECATION")
    val group by lazy { arguments?.getParcelable<BookGroup>("group") }
    val canDelete get() = group?.groupId?.isUserGroupId() == true
    val sorts by lazy { resources.getStringArray(R.array.book_sort).toList() }
    val sort get() = group?.bookSort?.takeIf { it + 1 in sorts.indices } ?: -1
    private var selectedCover: String? = null
    val cover get() = selectedCover ?: group?.cover

    protected fun editGroup(value: BookGroup?) {
        arguments = Bundle().apply { putParcelable("group", value?.copy()) }
    }

    protected abstract fun showCover(path: String)
    protected open fun coverLoading(loading: Boolean) = Unit
    private val pickerCover = EditorCover()
    internal val importingCover get() = pickerCover.loading

    fun chooseCover() {
        if (saving || importingCover) return
        selectImage.launch { mode = HandleFileContract.IMAGE }
    }

    private val selectImage = registerForActivityResult(HandleFileContract()) {
        val uri = it.uri ?: return@registerForActivityResult
        if (saving) return@registerForActivityResult
        pickerCover.select(viewLifecycleOwner.lifecycleScope, uri, ::coverLoading) { result ->
            result.onSuccess { path ->
                selectedCover = path
                showCover(path)
            }.onFailure { toastOnUi(it.localizedMessage ?: it.toString()) }
        }
    }

    fun save(name: String, bookSort: Int, refresh: Boolean) {
        viewLifecycleOwner.lifecycleScope.launch { saveAndWait(name, bookSort, refresh) }
    }

    suspend fun saveAndWait(name: String, bookSort: Int, refresh: Boolean): Boolean {
        require(bookSort + 1 in sorts.indices)
        val old = group
        val path = cover
        return write { saveGroupEdit(old, name, bookSort, refresh, path) }
    }

    private suspend fun write(action: () -> Unit): Boolean {
        if (saving) return false
        if (importingCover) {
            toastOnUi("正在读取封面，请稍后重试")
            return false
        }
        saving = true
        try {
            withContext(IO) { action() }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            saving = false
            toastOnUi(e.localizedMessage ?: e.toString())
            return false
        }
        dismissAllowingStateLoss()
        return true
    }

    fun deleteGroup() {
        val old = group ?: return
        if (!canDelete || saving || importingCover) return
        requireActivity().readerConfirmation(R.string.delete, getString(R.string.sure_del), R.string.yes) {
            if (it == true && view != null && dialog?.isShowing == true) {
                viewLifecycleOwner.lifecycleScope.launch { write { removeShelfGroup(old) } }
            }
        }
    }
}
