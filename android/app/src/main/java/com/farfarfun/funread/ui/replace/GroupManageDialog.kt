package com.farfarfun.funread.ui.replace

import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.base.SourceGroupsDialog

class GroupManageDialog : SourceGroupsDialog() {
    override val model: ReplaceRuleViewModel by activityViewModels()
}
