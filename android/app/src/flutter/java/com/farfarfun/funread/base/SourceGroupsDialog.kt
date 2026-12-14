package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.requestInputMethod
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch

abstract class SourceGroupsDialog(private val showOk: Boolean = false) :
    BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected abstract fun groups(): Flow<List<String>>
    protected abstract fun add(name: String)
    protected abstract fun rename(group: String, name: String)
    protected abstract fun delete(group: String)

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Groups()).commitNow()
        }
    }

    private fun edit(group: String? = null) {
        val title = if (group == null) R.string.add_group else R.string.group_edit
        alert(title = getString(title)) {
            val field = DialogEditTextBinding.inflate(layoutInflater)
            field.editView.setHint(R.string.group_name)
            if (group != null) field.editView.setText(group)
            customView { field.root }
            okButton {
                val name = field.editView.text?.toString().orEmpty()
                if (group != null) rename(group, name)
                else if (name.isNotBlank()) add(name)
            }
            cancelButton()
        }.requestInputMethod()
    }

    class Groups : ReaderPane("sourceGroups") {
        private val dialog get() = requireParentFragment() as SourceGroupsDialog
        private var names = emptyList<String>()
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.group_manage, "edit" to R.string.edit, "add" to R.string.add_group
        )

        override fun settings() = mapOf(
            "showOk" to dialog.showOk, "add" to requireContext().drawableBytes(R.drawable.ic_add)
        )

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "ready" -> lifecycleScope.launch {
                    dialog.groups().conflate().collect {
                        names = it
                        channel.invokeMethod("groups", it)
                    }
                }
                "add" -> dialog.edit()
                "edit", "delete" -> {
                    val name = call.arguments as String
                    if (name !in names) return
                    if (call.method == "edit") dialog.edit(name) else dialog.delete(name)
                }
                "ok" -> dialog.dismissAllowingStateLoss()
                else -> error("Unknown group action")
            }
        }
    }
}
