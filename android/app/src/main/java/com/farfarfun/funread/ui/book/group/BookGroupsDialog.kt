package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import android.view.View
import android.widget.TextView
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.GROUP_LIMIT_MESSAGE
import com.farfarfun.funread.api.ShelfGroupSelection
import com.farfarfun.funread.api.inShelfMask
import com.farfarfun.funread.api.isUserGroupId
import com.farfarfun.funread.api.retainedShelfMask
import com.farfarfun.funread.api.shelfGroups
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.help.book.selectGroup
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class GroupManageDialog : BookGroupsDialog(select = false)

class GroupSelectDialog() : BookGroupsDialog(select = true) {
    constructor(groupId: Long, requestCode: Int = -1) : this() {
        arguments = Bundle().apply {
            putLong("groupId", groupId)
            putInt("requestCode", requestCode)
        }
    }

    interface CallBack {
        fun upGroup(requestCode: Int, selection: ShelfGroupSelection)
    }
}

abstract class BookGroupsDialog(val select: Boolean) : BaseDialogFragment(
    if (select) R.layout.dialog_book_group_picker else R.layout.dialog_recycler_view
) {
    val viewModel: GroupViewModel by viewModels()
    private var groupId = 0L
    private var names: Map<Long, String>? = null
    private var confirming = false

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (names == null) groupId = arguments?.getLong("groupId") ?: 0L
        confirming = false
        val add = view.findViewById<Toolbar>(R.id.tool_bar).apply {
            setBackgroundColor(primaryColor)
            setTitle(if (select) R.string.group_select else R.string.group_manage)
            inflateMenu(R.menu.book_group_manage)
            menu.applyTint(context)
            setOnMenuItemClickListener {
                if (it.itemId == R.id.menu_add) {
                    if (!confirming && names.orEmpty().size < 64) showDialogFragment(GroupEditDialog())
                    else if (!confirming) toastOnUi(GROUP_LIMIT_MESSAGE)
                }
                true
            }
        }.menu.findItem(R.id.menu_add)
        add.isEnabled = false
        view.findViewById<View>(R.id.tv_cancel).setOnClickListener {
            confirming = false
            dismissAllowingStateLoss()
        }
        val ok = view.findViewById<TextView>(R.id.tv_ok).apply {
            visibility = View.VISIBLE
            setTextColor(context.accentColor)
            isEnabled = !select
            setOnClickListener {
                if (!select) {
                    dismissAllowingStateLoss()
                    return@setOnClickListener
                }
                val snapshot = names ?: return@setOnClickListener
                val selection = ShelfGroupSelection(groupId, snapshot)
                confirming = true
                isEnabled = false
                viewLifecycleOwner.lifecycleScope.launch {
                    try {
                        withContext(IO) { selection.confirm() }
                    } catch (e: Exception) {
                        ensureActive()
                        confirming = false
                        isEnabled = true
                        toastOnUi(e.localizedMessage)
                        return@launch
                    }
                    if (!confirming || dialog?.isShowing != true) return@launch
                    (activity as? GroupSelectDialog.CallBack)?.upGroup(
                        arguments?.getInt("requestCode", -1) ?: -1, selection
                    )
                    dismissAllowingStateLoss()
                }
            }
        }
        val rows = BookGroupRows.attach(this, view)
        viewLifecycleOwner.lifecycleScope.launch {
            shelfGroups().conflate().catch {
                AppLog.put("书籍分组界面获取分组数据失败\n${it.localizedMessage}", it)
                toastOnUi(it.localizedMessage)
                rows.display(emptyList())
                add.isEnabled = false
                ok.isEnabled = !select
            }.collect { all ->
                val users = all.filter { it.groupId.isUserGroupId() }
                if (select) groupId = retainedShelfMask(groupId, names, users)
                names = users.associate { it.groupId to it.groupName }
                rows.display(if (select) users else all)
                add.isEnabled = true
                ok.isEnabled = !confirming
            }
        }
    }

    fun edit(group: BookGroup) {
        if (!confirming) showDialogFragment(GroupEditDialog(group))
    }

    fun checked(group: BookGroup) = if (select) group.inShelfMask(groupId) else group.show

    fun toggle(group: BookGroup, value: Boolean) {
        if (confirming) return
        if (!select) viewModel.show(group, value)
        else groupId = selectGroup(groupId, group.groupId, value)
    }
}
