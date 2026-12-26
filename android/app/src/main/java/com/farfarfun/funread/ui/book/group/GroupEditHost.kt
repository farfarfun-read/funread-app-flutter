package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.isUserGroupId
import com.farfarfun.funread.api.removeShelfGroup
import com.farfarfun.funread.api.saveGroupEdit
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.readUri
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import splitties.init.appCtx
import java.io.FileOutputStream

abstract class GroupEditHost(layout: Int, fullScreen: Boolean) : BaseDialogFragment(layout, fullScreen) {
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

    fun chooseCover() {
        selectImage.launch { mode = HandleFileContract.IMAGE }
    }

    private val selectImage = registerForActivityResult(HandleFileContract()) {
        it.uri ?: return@registerForActivityResult
        readUri(it.uri) { fileDoc, inputStream ->
            try {
                var file = requireContext().externalFiles
                val suffix = fileDoc.name.substringAfterLast(".")
                val fileName = it.uri.inputStream(requireContext()).getOrThrow().use { tmp ->
                    MD5Utils.md5Encode(tmp) + ".$suffix"
                }
                file = FileUtils.createFileIfNotExist(file, "covers", fileName)
                FileOutputStream(file).use { outputStream ->
                    inputStream.copyTo(outputStream)
                }
                selectedCover = file.absolutePath
                showCover(file.absolutePath)
            } catch (e: Exception) {
                appCtx.toastOnUi(e.localizedMessage)
            }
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
        saving = true
        try {
            withContext(IO) { action() }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            saving = false
            toastOnUi(e.localizedMessage)
            return false
        }
        dismissAllowingStateLoss()
        return true
    }

    fun deleteGroup() {
        val old = group ?: return
        if (!canDelete || saving) return
        alert(R.string.delete, R.string.sure_del) {
            yesButton {
                viewLifecycleOwner.lifecycleScope.launch { write { removeShelfGroup(old) } }
            }
            noButton()
        }
    }
}
