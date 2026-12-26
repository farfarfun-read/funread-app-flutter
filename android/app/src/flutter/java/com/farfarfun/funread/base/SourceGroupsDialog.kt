package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch

abstract class SourceGroupsDialog(private val showOk: Boolean = false) :
    BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected abstract val model: SourceManageViewModel
    private var names = emptyList<String>()

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Groups()).commitNow()
        }
    }

    private suspend fun edit(group: String? = null) {
        val title = if (group == null) R.string.add_group else R.string.group_edit
        val name = ReaderChoiceDialog.edit(
            childFragmentManager, getString(title), group.orEmpty(), getString(R.string.group_name),
            requestKeyboard = true
        ) ?: return
        if (!isAdded) return
        if (group == null) {
            if (name.isNotBlank()) model.addGroup(name)
        } else if (group in names) model.upGroup(group, name)
    }

    class Groups : ReaderPane("sourceGroups") {
        private val dialog get() = requireParentFragment() as SourceGroupsDialog
        private var observer: Job? = null
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.group_manage, "edit" to R.string.edit, "add" to R.string.add_group
        )

        override fun settings() = mapOf(
            "showOk" to dialog.showOk, "add" to requireContext().drawableBytes(R.drawable.ic_add)
        )

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "ready" -> {
                    observer?.cancel()
                    observer = viewLifecycleOwner.lifecycleScope.launch {
                        dialog.model.groups().conflate().collect {
                            dialog.names = it
                            channel.invokeMethod("groups", it)
                        }
                    }
                }
                "add" -> dialog.edit()
                "edit", "delete" -> {
                    val name = call.arguments as String
                    if (name !in dialog.names) return
                    if (call.method == "edit") dialog.edit(name) else dialog.model.delGroup(name)
                }
                "ok" -> dialog.dismissAllowingStateLoss()
                else -> error("Unknown group action")
            }
        }
    }
}
