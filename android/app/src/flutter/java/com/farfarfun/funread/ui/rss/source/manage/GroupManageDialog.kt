package com.farfarfun.funread.ui.rss.source.manage

import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.base.SourceGroupsDialog

class GroupManageDialog : SourceGroupsDialog(showOk = true) {
    override val model: RssSourceViewModel by activityViewModels()
}
