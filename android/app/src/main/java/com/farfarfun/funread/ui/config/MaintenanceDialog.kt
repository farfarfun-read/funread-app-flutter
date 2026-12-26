package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall

internal fun OtherConfigFragment.confirmMaintenance(action: Maintenance) {
    showDialogFragment<MaintenanceDialog> { putString("action", action.name) }
}

class MaintenanceDialog : ReaderListDialog(height = 164) {
    override fun panel() = Panel()
    private val action get() = Maintenance.valueOf(requireNotNull(requireArguments().getString("action")))
    private var answered = false

    private fun answer(confirm: Boolean) {
        if (answered || dialog?.isShowing != true) return
        answered = true
        if (confirm) action.run((requireParentFragment() as OtherConfigFragment).viewModel)
        dismissAllowingStateLoss()
    }

    class Panel : ReaderPane("maintenance") {
        private val host get() = requireParentFragment() as MaintenanceDialog
        override val labels get() = mapOf(
            "title" to host.action.title, "cancel" to R.string.no, "ok" to android.R.string.ok
        )

        override fun settings() = mapOf(
            "message" to getString(host.action.message),
            "background" to requireContext().getCompatColor(R.color.background_card)
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "cancel", "ok" -> host.answer(call.method == "ok")
            }
            return null
        }
    }
}
