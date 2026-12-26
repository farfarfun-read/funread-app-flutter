package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import android.view.View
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
import com.farfarfun.funread.help.book.selectGroup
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

abstract class BookGroupsDialog(val select: Boolean) : BaseDialogFragment(BookGroupRows.layout(select)) {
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
        val rows = BookGroupRows.attach(this, view)
        viewLifecycleOwner.lifecycleScope.launch {
            shelfGroups().conflate().catch {
                AppLog.put("书籍分组界面获取分组数据失败\n${it.localizedMessage}", it)
                toastOnUi(it.localizedMessage)
                rows.display(emptyList())
                names = null
                rows.buttons(false, !select)
            }.collect { all ->
                val users = all.filter { it.groupId.isUserGroupId() }
                if (select) groupId = retainedShelfMask(groupId, names, users)
                names = users.associate { it.groupId to it.groupName }
                rows.display(if (select) users else all)
                rows.buttons(!confirming, !confirming)
            }
        }
    }

    internal fun addGroup() {
        val current = names ?: return
        if (confirming) return
        if (current.size < 64) showDialogFragment(GroupEditDialog()) else toastOnUi(GROUP_LIMIT_MESSAGE)
    }

    internal fun cancelGroup() {
        confirming = false
        dismissAllowingStateLoss()
    }

    internal fun acceptGroup(rows: BookGroupRows) {
        if (confirming) return
        if (!select) return dismissAllowingStateLoss()
        val selection = ShelfGroupSelection(groupId, names ?: return)
        confirming = true
        rows.buttons(false, false)
        viewLifecycleOwner.lifecycleScope.launch {
            try {
                withContext(IO) { selection.confirm() }
                if (!confirming || dialog?.isShowing != true) return@launch
                (activity as? GroupSelectDialog.CallBack)?.upGroup(
                    arguments?.getInt("requestCode", -1) ?: -1, selection
                )
                dismissAllowingStateLoss()
            } catch (e: Exception) {
                ensureActive()
                confirming = false
                rows.buttons(names != null, names != null)
                toastOnUi(e.localizedMessage)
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
