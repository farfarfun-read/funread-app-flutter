package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.viewModels
import androidx.lifecycle.ViewModel
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.SourceFields
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.ui.widget.text.EditEntity
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

abstract class HttpTtsForm : BaseDialogFragment(R.layout.dialog_flutter_http_tts, true) {
    private lateinit var panel: Fields
    private val draft by viewModels<Draft>()

    class Draft : ViewModel() {
        var rows = arrayListOf<EditEntity>()
    }

    protected abstract fun menuAction(id: Int)

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        panel = childFragmentManager.findFragmentById(R.id.source_fields) as? Fields ?: Fields().also {
            childFragmentManager.beginTransaction().add(R.id.source_fields, it).commitNow()
        }
        if (draft.rows.isEmpty()) initView(HttpTTS(concurrentRate = ""))
        else panel.editEntities = draft.rows
    }

    fun initView(httpTTS: HttpTTS) {
        draft.rows = arrayListOf(
            EditEntity("name", httpTTS.name, R.string.name),
            EditEntity("url", httpTTS.url, "url"),
            EditEntity("contentType", httpTTS.contentType, "Content-Type"),
            EditEntity("concurrentRate", httpTTS.concurrentRate, R.string.concurrent_rate),
            EditEntity("loginUrl", httpTTS.loginUrl, R.string.login_url),
            EditEntity("loginUi", httpTTS.loginUi, R.string.login_ui),
            EditEntity("loginCheckJs", httpTTS.loginCheckJs, R.string.login_check_js),
            EditEntity("header", httpTTS.header, R.string.source_http_header)
        )
        panel.editEntities = draft.rows
    }

    protected fun formData(id: Long): HttpTTS {
        val data = panel.editEntities.associate { it.key to it.value.orEmpty() }
        return HttpTTS(
            id = id, name = data.getValue("name"), url = data.getValue("url"),
            contentType = data.getValue("contentType"), concurrentRate = data.getValue("concurrentRate"),
            loginUrl = data.getValue("loginUrl"), loginUi = data.getValue("loginUi"),
            loginCheckJs = data.getValue("loginCheckJs"), header = data.getValue("header")
        )
    }

    class Fields : SourceFields() {
        private val host get() = requireParentFragment() as HttpTtsForm
        private val toolbar by lazy { SpeechToolbar(requireContext(), editing = true) }
        override fun shouldAttachEngineToActivity() = false

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "menu" -> return if (call.arguments == true) capturePickerBack(host.dialog) else releasePickerBack()
                "item" -> return toolbar.accept(call.arguments, host::menuAction)
                "height" -> Unit
                else -> return super.handle(call)
            }
            val root = host.requireView()
            val body = root.findViewById<View>(R.id.source_fields)
            val available = root.height - root.paddingTop - root.paddingBottom
            val size = (call.arguments as Int).dpToPx()
            val height = if (size in 1..available) size else ViewGroup.LayoutParams.MATCH_PARENT
            if (body.layoutParams.height != height) body.layoutParams = body.layoutParams.also { it.height = height }
            return null
        }

        override fun settings() = super.settings() + mapOf(
            "toolbar" to toolbar.settings,
            "card" to requireContext().getColor(R.color.background_card),
            "maxLines" to Int.MAX_VALUE,
            "fieldSyntax" to mapOf(
                "name" to "plain", "contentType" to "code", "concurrentRate" to "code",
                "loginUi" to "json", "loginCheckJs" to "js"
            )
        )
    }
}
