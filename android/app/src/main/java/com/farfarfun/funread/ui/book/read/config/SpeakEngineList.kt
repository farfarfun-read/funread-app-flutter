package com.farfarfun.funread.ui.book.read.config

import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall

abstract class SpeakEngineList : BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected val viewModel: SpeakEngineViewModel by viewModels()
    protected lateinit var adapter: Panel
    protected var ttsEngine: String?
        get() = viewModel.selected
        set(value) { viewModel.selected = value }

    protected abstract fun menuAction(id: Int)
    protected abstract fun commitChoice(bookOnly: Boolean)
    protected abstract fun chooseHttp(httpTTS: HttpTTS)

    protected fun attachList() {
        val container = R.id.dialog_flutter_content
        adapter = childFragmentManager.findFragmentById(container) as? Panel ?: Panel().also {
            childFragmentManager.beginTransaction().add(container, it).commitNow()
        }
    }

    protected fun upTts(tts: String) {
        ttsEngine = tts
        adapter.refresh()
    }

    class Panel : ReaderPane("speakEngines") {
        private val host get() = requireParentFragment() as SpeakEngineList
        private val systems get() = host.viewModel.systems
        private var revision = 0L
        private var engines = emptyList<HttpTTS>()
        private var ready = false

        override fun shouldAttachEngineToActivity() = false
        private val toolbar by lazy { SpeechToolbar(requireContext(), editing = false) }
        override val labels = mapOf("edit" to R.string.edit, "book" to R.string.book, "general" to R.string.general)

        override fun onDestroyView() {
            ready = false
            super.onDestroyView()
        }

        fun setItems(items: List<HttpTTS>) {
            if (engines != items) revision++
            engines = items
            refresh()
        }

        fun refresh() {
            if (ready) channel.invokeMethod("changed", null)
        }

        override fun settings(): Map<String, Any> {
            val selected = host.ttsEngine
            val system = host.viewModel.selectedSystem
            val rows = systems.map {
                mapOf("id" to "sys:${it.value}", "title" to it.title, "checked" to (system == it.value))
            } + engines.map {
                mapOf("id" to it.id.toString(), "version" to revision.toString(),
                    "title" to it.name, "checked" to (selected == it.id.toString()))
            }
            ready = true
            return mapOf("items" to rows, "toolbar" to toolbar.settings,
                "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
                "delete" to requireContext().drawableBytes(R.drawable.ic_clear_all))
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "menu" -> return if (call.arguments == true) capturePickerBack(host.dialog) else releasePickerBack()
                "item" -> return toolbar.accept(call.arguments, host::menuAction)
                "book", "general" -> return host.commitChoice(bookOnly = call.method == "book")
                "cancel" -> return host.dismissAllowingStateLoss()
            }
            val id = when (val args = call.arguments) {
                is String -> args
                is Map<*, *> -> args["id"] as? String
                else -> null
            } ?: return null
            if (id.startsWith("sys:")) {
                require(call.method == "select")
                val system = systems.firstOrNull { it.value == id.removePrefix("sys:") } ?: return null
                host.upTts(GSON.toJson(system))
                return null
            }
            if (call.arguments !is Map<*, *> || call.argument<String>("version") != revision.toString()) return null
            val engine = engines.firstOrNull { it.id.toString() == id } ?: return null
            when (call.method) {
                "select" -> host.chooseHttp(engine)
                "edit" -> host.showDialogFragment(HttpTtsEditDialog(engine.id))
                "delete" -> host.viewModel.delete(engine)
                else -> error("Unknown speech engine action")
            }
            return null
        }
    }
}
