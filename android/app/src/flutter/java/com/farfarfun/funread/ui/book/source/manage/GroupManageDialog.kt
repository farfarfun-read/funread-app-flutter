package com.farfarfun.funread.ui.book.source.manage

import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.base.SourceGroupsDialog

class GroupManageDialog : SourceGroupsDialog() {
    override val model: BookSourceViewModel by activityViewModels()
}
