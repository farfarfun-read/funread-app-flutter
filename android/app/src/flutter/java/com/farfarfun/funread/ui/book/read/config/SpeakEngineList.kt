package com.farfarfun.funread.ui.book.read.config

import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.databinding.DialogRecyclerViewBinding
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.isJsonObject
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import io.flutter.plugin.common.MethodCall

abstract class SpeakEngineList : BaseDialogFragment(R.layout.dialog_recycler_view) {
    protected val binding by viewBinding(DialogRecyclerViewBinding::bind)
    protected val viewModel: SpeakEngineViewModel by viewModels()
    protected lateinit var adapter: Panel
    protected var ttsEngine: String? = ReadAloud.ttsEngine

    protected abstract fun chooseHttp(httpTTS: HttpTTS)

    protected fun attachList() = binding.run {
        toolBar.setTitleTextColor(primaryTextColor)
        recyclerView.gone()
        flutterList.visible()
        adapter = childFragmentManager.findFragmentById(R.id.flutter_list) as? Panel ?: Panel().also {
            childFragmentManager.beginTransaction().add(R.id.flutter_list, it).commitNow()
        }
    }

    protected fun upTts(tts: String) {
        ttsEngine = tts
        adapter.refresh()
    }

    class Panel : ReaderPane("speakEngines") {
        private val host get() = requireParentFragment() as SpeakEngineList
        private val systems by lazy {
            listOf(SelectItem("系统默认", "")) + host.viewModel.sysEngines.map { SelectItem(it.label, it.name) }
        }
        private var engines = emptyList<HttpTTS>()
        private var ready = false

        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("edit" to R.string.edit)

        fun getItems() = engines

        fun setItems(items: List<HttpTTS>) {
            engines = items
            refresh()
        }

        fun refresh() {
            if (ready) channel.invokeMethod("changed", null)
        }

        override fun settings(): Map<String, Any> {
            val selected = host.ttsEngine
            val system = when {
                selected == null -> ""
                selected.isJsonObject() -> GSON.fromJsonObject<SelectItem<String>>(selected).getOrNull()?.value.orEmpty()
                else -> null
            }
            val rows = systems.map {
                mapOf("id" to "sys:${it.value}", "title" to it.title, "checked" to (system == it.value))
            } + engines.map {
                mapOf("id" to it.id.toString(), "title" to it.name, "checked" to (selected == it.id.toString()))
            }
            ready = true
            return mapOf("items" to rows,
                "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
                "delete" to requireContext().drawableBytes(R.drawable.ic_clear_all))
        }

        override suspend fun handle(call: MethodCall): Any? {
            val id = call.arguments as String
            if (id.startsWith("sys:")) {
                require(call.method == "select")
                val system = systems.first { it.value == id.removePrefix("sys:") }
                host.upTts(GSON.toJson(system))
                return null
            }
            val engine = engines.firstOrNull { it.id.toString() == id } ?: return null
            when (call.method) {
                "select" -> host.chooseHttp(engine)
                "edit" -> host.showDialogFragment(HttpTtsEditDialog(engine.id))
                "delete" -> appDb.httpTTSDao.delete(engine)
                else -> error("Unknown speech engine action")
            }
            return null
        }
    }
}
