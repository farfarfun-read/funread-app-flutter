package com.farfarfun.funread.ui.book.import.remote

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.AppConst.DEFAULT_WEBDAV_ID
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch

class ServersDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    interface Callback {
        fun onDialogDismiss(tag: String)
    }

    private val model by viewModels<ServersViewModel>()

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        (activity as? Callback)?.onDialogDismiss("serversDialog")
    }

    class Panel : ReaderPane("servers") {
        private var servers = emptyList<Server>()
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.server_config, "add" to R.string.create, "edit" to R.string.edit,
            "default" to R.string.text_default, "prompt" to R.string.draw, "confirm" to R.string.sure_del,
            "yes" to R.string.yes, "no" to R.string.no
        )

        override fun settings() = mapOf(
            "selected" to AppConfig.remoteServerId,
            "add" to requireContext().drawableBytes(R.drawable.ic_add),
            "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
            "delete" to requireContext().drawableBytes(R.drawable.ic_outline_delete)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val host = requireParentFragment() as ServersDialog
            val id = (call.arguments as? Number)?.toLong()
            when (call.method) {
                "ready" -> viewLifecycleOwner.lifecycleScope.launch {
                    appDb.serverDao.observeAll().catch {
                        AppLog.put("服务器配置界面获取数据失败\n${it.localizedMessage}", it)
                    }.collect { rows ->
                        servers = rows
                        channel.invokeMethod("rows", rows.map { mapOf("id" to it.id, "name" to it.name) })
                    }
                }
                "add" -> host.showDialogFragment(ServerConfigDialog())
                "edit" -> servers.find { it.id == id }?.let { host.showDialogFragment(ServerConfigDialog(it.id)) }
                "delete" -> servers.find { it.id == id }?.let { host.model.delete(it) }
                "default", "ok", "cancel" -> {
                    if (call.method == "default") AppConfig.remoteServerId = DEFAULT_WEBDAV_ID
                    if (call.method == "ok") AppConfig.remoteServerId = requireNotNull(id)
                    host.dismissAllowingStateLoss()
                }
                else -> error("Unknown server list action")
            }
            return null
        }
    }
}
