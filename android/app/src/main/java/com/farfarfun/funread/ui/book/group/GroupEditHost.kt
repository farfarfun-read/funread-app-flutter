package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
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
import splitties.init.appCtx
import java.io.FileOutputStream

abstract class GroupEditHost(layout: Int, fullScreen: Boolean) : BaseDialogFragment(layout, fullScreen) {
    private val viewModel by viewModels<GroupViewModel>()
    @Suppress("DEPRECATION")
    val group by lazy { arguments?.getParcelable<BookGroup>("group") }
    val canDelete get() = group?.let { it.groupId > 0 || it.groupId == Long.MIN_VALUE } == true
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

    fun save(name: String, bookSort: Int, refresh: Boolean): Boolean {
        if (name.isEmpty()) {
            toastOnUi("分组名称不能为空")
            return false
        }
        require(bookSort + 1 in sorts.indices)
        val old = group
        if (old == null) {
            viewModel.addGroup(name, bookSort, refresh, cover) { dismiss() }
        } else {
            viewModel.upGroup(old.copy(groupName = name, bookSort = bookSort, cover = cover, enableRefresh = refresh)) {
                dismiss()
            }
        }
        return true
    }

    fun deleteGroup() {
        val old = group ?: return
        if (!canDelete) return
        alert(R.string.delete, R.string.sure_del) {
            yesButton { viewModel.delGroup(old) { dismiss() } }
            noButton()
        }
    }
}
