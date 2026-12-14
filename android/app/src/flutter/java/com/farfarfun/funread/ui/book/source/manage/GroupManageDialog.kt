package com.farfarfun.funread.ui.book.source.manage

import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.base.SourceGroupsDialog
import com.farfarfun.funread.data.appDb

class GroupManageDialog : SourceGroupsDialog() {
    private val model: BookSourceViewModel by activityViewModels()
    override fun groups() = appDb.bookSourceDao.flowGroups()
    override fun add(name: String) = model.addGroup(name)
    override fun rename(group: String, name: String) = model.upGroup(group, name)
    override fun delete(group: String) = model.delGroup(group)
}
