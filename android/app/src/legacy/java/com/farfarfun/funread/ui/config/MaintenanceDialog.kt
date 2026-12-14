package com.farfarfun.funread.ui.config

import com.farfarfun.funread.lib.dialogs.alert

internal fun OtherConfigFragment.confirmMaintenance(action: Maintenance) {
    alert(action.title, action.message) {
        okButton { action.run(viewModel) }
        noButton()
    }
}
