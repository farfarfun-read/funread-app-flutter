package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.databinding.DialogBookGroupEditBinding
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import splitties.views.onClick

class GroupEditDialog() : GroupEditHost(R.layout.dialog_book_group_edit, false) {
    constructor(bookGroup: BookGroup?) : this() { editGroup(bookGroup) }
    private val binding by viewBinding(DialogBookGroupEditBinding::bind)

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    override fun showCover(path: String) {
        binding.ivCover.load(path)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        binding.run {
            toolBar.setBackgroundColor(primaryColor)
            if (group == null) toolBar.title = getString(R.string.add_group)
            tieGroupName.setText(group?.groupName)
            ivCover.load(cover)
            spSort.setSelection(sort + 1)
            cbEnableRefresh.isChecked = group?.enableRefresh ?: true
            btnDelete.visible(canDelete)
            ivCover.onClick { chooseCover() }
            btnCancel.onClick { dismiss() }
            btnOk.onClick {
                save(tieGroupName.text.toString(), spSort.selectedItemPosition - 1, cbEnableRefresh.isChecked)
            }
            btnDelete.onClick { deleteGroup() }
        }
    }
}
