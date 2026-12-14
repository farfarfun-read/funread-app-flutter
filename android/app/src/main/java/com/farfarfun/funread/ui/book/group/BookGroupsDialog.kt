package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import android.view.View
import android.widget.TextView
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

class GroupManageDialog : BookGroupsDialog(select = false)

class GroupSelectDialog() : BookGroupsDialog(select = true) {
    constructor(groupId: Long, requestCode: Int = -1) : this() {
        arguments = Bundle().apply {
            putLong("groupId", groupId)
            putInt("requestCode", requestCode)
        }
    }

    interface CallBack {
        fun upGroup(requestCode: Int, groupId: Long)
    }
}

abstract class BookGroupsDialog(val select: Boolean) : BaseDialogFragment(
    if (select) R.layout.dialog_book_group_picker else R.layout.dialog_recycler_view
) {
    val viewModel: GroupViewModel by viewModels()
    private var groupId = 0L

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        groupId = arguments?.getLong("groupId") ?: 0L
        val dao = appDb.bookGroupDao
        view.findViewById<Toolbar>(R.id.tool_bar).apply {
            setBackgroundColor(primaryColor)
            setTitle(if (select) R.string.group_select else R.string.group_manage)
            inflateMenu(R.menu.book_group_manage)
            menu.applyTint(context)
            setOnMenuItemClickListener {
                if (it.itemId == R.id.menu_add) {
                    if (select || dao.canAddGroup) showDialogFragment(GroupEditDialog())
                    else toastOnUi("分组已达上限(64个)")
                }
                true
            }
        }
        view.findViewById<View>(R.id.tv_cancel).setOnClickListener { dismissAllowingStateLoss() }
        view.findViewById<TextView>(R.id.tv_ok).apply {
            visibility = View.VISIBLE
            setTextColor(context.accentColor)
            setOnClickListener {
                if (select) (activity as? GroupSelectDialog.CallBack)?.upGroup(
                    arguments?.getInt("requestCode", -1) ?: -1, groupId
                )
                dismissAllowingStateLoss()
            }
        }
        val rows = BookGroupRows.attach(this, view)
        viewLifecycleOwner.lifecycleScope.launch {
            val groups = if (select) dao.flowSelect() else dao.flowAll().catch {
                AppLog.put("书籍分组管理界面获取分组数据失败\n${it.localizedMessage}", it)
            }.flowOn(IO)
            groups.conflate().collect { rows.display(it) }
        }
    }

    fun edit(group: BookGroup) = showDialogFragment(GroupEditDialog(group))

    fun checked(group: BookGroup) = if (select) groupId and group.groupId > 0 else group.show

    fun toggle(group: BookGroup, value: Boolean) {
        if (!select) viewModel.upGroup(group.copy(show = value))
        else if (NativeCore.available) groupId = NativeCore.selectGroup(groupId, group.groupId, value)
        else if (value != checked(group)) {
            groupId = if (value) groupId + group.groupId else groupId - group.groupId
        }
    }
}
