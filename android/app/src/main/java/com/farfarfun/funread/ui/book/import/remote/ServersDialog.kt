package com.farfarfun.funread.ui.book.import.remote

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.importServer
import com.farfarfun.funread.api.removeImportServer
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.api.chooseImportServer
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.AppConst.DEFAULT_WEBDAV_ID
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class ServersDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    interface Callback {
        fun onDialogDismiss(tag: String)
    }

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
        private var observer: Job? = null
        private var closing = false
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
            if (closing) return null
            val id = call.argument<Number>("id")?.toLong()
            val revision = call.argument<Number>("revision")?.toLong()
            if (id != null && revision != appDb.revision("servers")) return null
            val selected = if (id == null || id == DEFAULT_WEBDAV_ID) null else {
                withContext(IO) { importServer(id, requireNotNull(revision)) } ?: return null
            }
            when (call.method) {
                "ready" -> {
                    observer?.cancel()
                    observer = viewLifecycleOwner.lifecycleScope.launch {
                        appDb.changes("servers").collect {
                            val store = withContext(IO) { appDb.readHandle() }
                            channel.invokeMethod("rows", mapOf("revision" to appDb.revision("servers"), "store" to store))
                        }
                    }
                }
                "add" -> host.showDialogFragment(ServerConfigDialog())
                "edit" -> selected?.let { host.showDialogFragment(ServerConfigDialog(it.id)) }
                "delete" -> if (selected != null) try {
                    withContext(IO) { removeImportServer(selected) }
                } catch (error: Exception) {
                    currentCoroutineContext().ensureActive()
                    context?.toastOnUi(error.localizedMessage)
                }
                "default", "ok", "cancel" -> {
                    if (call.method == "ok" && selected == null && id != DEFAULT_WEBDAV_ID) return null
                    closing = true
                    if (call.method != "cancel") try {
                        withContext(IO) { chooseImportServer(if (call.method == "default") null else selected) }
                    } catch (error: Exception) {
                        currentCoroutineContext().ensureActive()
                        closing = false
                        context?.toastOnUi(error.localizedMessage)
                        return null
                    }
                    host.dismissAllowingStateLoss()
                }
                else -> error("Unknown server list action")
            }
            return null
        }
    }
}
