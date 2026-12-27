package com.farfarfun.funread.ui.replace

import android.app.Application
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.base.SourceManageViewModel
import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.base.SourceGroupsDialog

class GroupManageDialog : SourceGroupsDialog() {
    class Groups(application: Application) : SourceManageViewModel(application, GroupList.Replace)
    override val model: Groups by activityViewModels()
}
