package com.farfarfun.funread.ui.book.read.config
import android.content.Context
import android.view.ViewGroup
import android.widget.RadioButton
import androidx.fragment.app.viewModels
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.databinding.DialogRecyclerViewBinding
import com.farfarfun.funread.databinding.ItemHttpTtsBinding
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.isJsonObject
import com.farfarfun.funread.utils.setEdgeEffectColor
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible

abstract class SpeakEngineList : BaseDialogFragment(R.layout.dialog_recycler_view) {
    protected val binding by viewBinding(DialogRecyclerViewBinding::bind)
    protected val viewModel: SpeakEngineViewModel by viewModels()
    protected val adapter by lazy { Adapter(requireContext()) }
    protected var ttsEngine: String? = ReadAloud.ttsEngine
    private val sysTtsViews = arrayListOf<RadioButton>()

    protected abstract fun chooseHttp(httpTTS: HttpTTS)

    protected fun attachList() = binding.run {
        recyclerView.setEdgeEffectColor(primaryColor)
        recyclerView.layoutManager = LinearLayoutManager(requireContext())
        recyclerView.adapter = adapter
        adapter.addHeaderView {
            ItemHttpTtsBinding.inflate(layoutInflater, recyclerView, false).apply {
                sysTtsViews.add(cbName)
                ivEdit.gone()
                ivMenuDelete.gone()
                labelSys.visible()
                cbName.text = "系统默认"
                cbName.tag = ""
                cbName.isChecked = ttsEngine == null || ttsEngine!!.isJsonObject()
                        && GSON.fromJsonObject<SelectItem<String>>(ttsEngine)
                    .getOrNull()?.value.isNullOrEmpty()
                cbName.setOnClickListener {
                    upTts(GSON.toJson(SelectItem("系统默认", "")))
                }
            }
        }
        viewModel.sysEngines.forEach { engine ->
            adapter.addHeaderView {
                ItemHttpTtsBinding.inflate(layoutInflater, recyclerView, false).apply {
                    sysTtsViews.add(cbName)
                    ivEdit.gone()
                    ivMenuDelete.gone()
                    labelSys.visible()
                    cbName.text = engine.label
                    cbName.tag = engine.name
                    cbName.isChecked = GSON.fromJsonObject<SelectItem<String>>(ttsEngine)
                        .getOrNull()?.value == cbName.tag
                    cbName.setOnClickListener {
                        upTts(GSON.toJson(SelectItem(engine.label, engine.name)))
                    }
                }
            }
        }
    }

    protected fun upTts(tts: String) {
        ttsEngine = tts
        sysTtsViews.forEach {
            it.isChecked = GSON.fromJsonObject<SelectItem<String>>(ttsEngine)
                .getOrNull()?.value == it.tag
        }
        adapter.notifyItemRangeChanged(adapter.getHeaderCount(), adapter.itemCount)
    }

    inner class Adapter(context: Context) :
        RecyclerAdapter<HttpTTS, ItemHttpTtsBinding>(context) {

        override fun getViewBinding(parent: ViewGroup): ItemHttpTtsBinding {
            return ItemHttpTtsBinding.inflate(inflater, parent, false)
        }

        override fun convert(
            holder: ItemViewHolder,
            binding: ItemHttpTtsBinding,
            item: HttpTTS,
            payloads: MutableList<Any>
        ) {
            binding.apply {
                cbName.text = item.name
                cbName.isChecked = item.id.toString() == ttsEngine
            }
        }

        override fun registerListener(holder: ItemViewHolder, binding: ItemHttpTtsBinding) {
            binding.run {
                cbName.setOnClickListener {
                    getItemByLayoutPosition(holder.layoutPosition)?.let { httpTTS ->
                        chooseHttp(httpTTS)
                    }
                }
                ivEdit.setOnClickListener {
                    val id = getItemByLayoutPosition(holder.layoutPosition)!!.id
                    showDialogFragment(HttpTtsEditDialog(id))
                }
                ivMenuDelete.setOnClickListener {
                    getItemByLayoutPosition(holder.layoutPosition)?.let { httpTTS ->
                        appDb.httpTTSDao.delete(httpTTS)
                    }
                }
            }
        }

    }

}
