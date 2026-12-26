package com.farfarfun.funread.ui.login

import com.farfarfun.funread.appCtx
import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.activityViewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.loginAction
import com.farfarfun.funread.api.submitLogin
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.rule.RowUi
import com.farfarfun.funread.databinding.DialogLoginBinding
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.api.requireCurrentSource
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext


class SourceLoginDialog : BaseDialogFragment(R.layout.dialog_login, true) {

    internal val binding by viewBinding(DialogLoginBinding::bind)
    internal var rows = emptyList<RowUi>()
        private set
    internal val source get() = viewModel.source
    private val viewModel by activityViewModels<SourceLoginViewModel>()

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        val source = viewModel.source ?: return
        try {
            rows = source.loginUi().orEmpty()
            rows.forEach { row ->
                if (row.type in listOf(RowUi.Type.text, RowUi.Type.password, RowUi.Type.button)) {
                    java.util.Objects.requireNonNull(row.name)
                }
            }
        } catch (e: Exception) {
            AppLog.put("登录UI JSON 数据错误", e, true)
            dismissAllowingStateLoss()
            return
        }
        LoginFields.attach(this)
    }

    internal fun menu(key: String) {
        val source = source ?: return
        if (key == "log") {
            showDialogFragment<AppLogDialog>()
            return
        }
        if (key == "header" || key == "remove") loginHeader(source, remove = key == "remove")
    }

    private var submitting = false

    internal fun applyFields(button: Int?, values: List<*>) {
        val source = source ?: return
        if (submitting || values.size != rows.size) return
        val data = hashMapOf<String, String>()
        rows.forEachIndexed { index, row ->
            if (row.type == RowUi.Type.text || row.type == RowUi.Type.password) {
                data[row.name] = values[index] as? String ?: return
            }
        }
        if (button == null) return login(source, data)
        val rowUi = rows.getOrNull(button) ?: return
        if (rowUi.type != RowUi.Type.button) return
        viewLifecycleOwner.lifecycleScope.launch(IO) {
            if (rowUi.action.isAbsUrl()) {
                context?.openUrl(rowUi.action!!)
            } else if (rowUi.action != null) {
                kotlin.runCatching {
                    source.loginAction(rowUi.action!!, data)
                }.onFailure { e ->
                    ensureActive()
                    AppLog.put("LoginUI Button ${rowUi.name} JavaScript error", e)
                }
            }
        }
    }

    private fun login(source: BaseSource, loginData: HashMap<String, String>) {
        submitting = true
        viewLifecycleOwner.lifecycleScope.launch {
            try {
                withContext(IO) { source.submitLogin(loginData) }
                if (loginData.isNotEmpty()) context?.toastOnUi(R.string.success)
                dismissAllowingStateLoss()
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("登录出错", e)
                context?.toastOnUi("登录出错\n${e.localizedMessage}")
            } finally {
                submitting = false
            }
        }
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        activity?.finish()
    }

}

internal fun BaseDialogFragment.loginHeader(source: BaseSource?, remove: Boolean) {
    viewLifecycleOwner.lifecycleScope.launch {
        try {
            val header = withContext(IO) {
                source?.requireCurrentSource()
                if (remove) {
                    source?.removeLoginHeader()
                    null
                } else source?.getLoginHeader()
            }
            if (remove || !isResumed) return@launch
            requireActivity().readerConfirmation(R.string.login_header, header.orEmpty(),
                positive = if (header == null) android.R.string.ok else R.string.copy_text,
                negative = 0) { copy ->
                if (copy == true && header != null) appCtx.sendToClip(header)
            }
        } catch (e: Exception) {
            ensureActive()
            context?.toastOnUi(e.localizedMessage.orEmpty())
        }
    }
}
