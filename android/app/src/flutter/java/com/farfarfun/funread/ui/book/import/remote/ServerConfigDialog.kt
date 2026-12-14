package com.farfarfun.funread.ui.book.import.remote

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class ServerConfigDialog() : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    constructor(id: Long) : this() {
        arguments = Bundle().apply { putLong("id", id) }
    }

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    class Editor : ReaderPane("ruleEdit") {
        private lateinit var server: Server
        private val keys = listOf("url", "username", "password")
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.server_config, "name" to R.string.name, "save" to R.string.action_save
        )
        override fun settings() = mapOf(
            "serverType" to resources.getStringArray(R.array.server_type).single(),
            "card" to requireContext().getColor(R.color.background_card),
            "save" to requireContext().drawableBytes(R.drawable.ic_save)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val host = requireParentFragment() as ServerConfigDialog
            when (call.method) {
                "load" -> {
                    val id = host.arguments?.getLong("id")
                    return withContext(IO) {
                        server = id?.let { appDb.serverDao.get(it) } ?: Server()
                        val config = server.getConfigJsonObject()
                        keys.associateWith { config?.optString(it).orEmpty() } + ("name" to server.name)
                    }
                }
                "save" -> {
                    val config = hashMapOf<String, String>()
                    for (key in keys) config[key] = requireNotNull(call.argument<String>(key))
                    val draft = server.copy(name = requireNotNull(call.argument<String>("name")),
                        type = Server.TYPE.WEBDAV, config = GSON.toJson(config))
                    try {
                        withContext(IO) { appDb.serverDao.insert(draft) }
                    } catch (error: android.database.SQLException) {
                        context?.toastOnUi("保存出错\n${error.localizedMessage}")
                        return false
                    }
                }
                "cancel" -> Unit
                else -> error("Unknown server editor action")
            }
            host.dismissAllowingStateLoss()
            return null
        }
    }
}
