package com.farfarfun.funread.base

import androidx.core.os.bundleOf
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import io.flutter.plugin.common.MethodCall

internal fun FragmentActivity.chooseCharset(setting: CharsetSetting) {
    val manager = supportFragmentManager
    if (manager.isStateSaved || manager.findFragmentByTag("charset") != null) return
    CharsetDialog().apply {
        arguments = bundleOf("setting" to setting.name, "initial" to setting.value)
    }.showNow(manager, "charset")
}

class CharsetDialog : ReaderFormDialog() {
    private val setting get() = CharsetSetting.valueOf(requireNotNull(requireArguments().getString("setting")))

    override fun panel() = Panel()

    class Panel : ReaderFormDialog.Editor("readerChoice") {
        private val host get() = requireParentFragment() as CharsetDialog
        override val labels = mapOf("ok" to android.R.string.ok, "cancel" to android.R.string.cancel)

        override fun settings() = mapOf(
            "initial" to host.requireArguments().getString("initial").orEmpty(),
            "hint" to host.setting.hint,
            "title" to getString(R.string.set_charset), "charsets" to AppConst.charsets
        )

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "save" -> host.setting.value = call.arguments as String
                "cancel" -> Unit
                else -> error("Unknown charset action")
            }
            host.dismissAllowingStateLoss()
        }
    }
}
