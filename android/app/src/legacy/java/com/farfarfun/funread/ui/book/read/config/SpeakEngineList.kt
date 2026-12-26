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
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.databinding.DialogRecyclerViewBinding
import com.farfarfun.funread.databinding.ItemHttpTtsBinding
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.setEdgeEffectColor
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible

abstract class SpeakEngineList : BaseDialogFragment(R.layout.dialog_recycler_view) {
    protected val binding by viewBinding(DialogRecyclerViewBinding::bind)
    protected val viewModel: SpeakEngineViewModel by viewModels()
    protected lateinit var adapter: Adapter
    protected var ttsEngine: String?
        get() = viewModel.selected
        set(value) { viewModel.selected = value }
    private val sysTtsViews = arrayListOf<RadioButton>()

    protected abstract fun menuAction(id: Int)
    protected abstract fun commitChoice(bookOnly: Boolean)
    protected abstract fun chooseHttp(httpTTS: HttpTTS)

    protected fun attachList() = binding.run {
        toolBar.setBackgroundColor(primaryColor)
        toolBar.setTitle(R.string.speak_engine)
        tvFooterLeft.setText(R.string.book)
        tvFooterLeft.visible()
        tvFooterLeft.setOnClickListener { commitChoice(bookOnly = true) }
        tvOk.setText(R.string.general)
        tvOk.visible()
        tvOk.setOnClickListener { commitChoice(bookOnly = false) }
        tvCancel.visible()
        tvCancel.setOnClickListener {
            dismissAllowingStateLoss()
        }
        toolBar.inflateMenu(R.menu.speak_engine)
        toolBar.menu.applyTint(requireContext())
        toolBar.setOnMenuItemClickListener { menuAction(it.itemId); true }
        recyclerView.setEdgeEffectColor(primaryColor)
        recyclerView.layoutManager = LinearLayoutManager(requireContext())
        sysTtsViews.clear()
        adapter = Adapter(requireContext())
        recyclerView.adapter = adapter
        viewModel.systems.forEach { engine ->
            adapter.addHeaderView {
                ItemHttpTtsBinding.inflate(layoutInflater, recyclerView, false).apply {
                    sysTtsViews.add(cbName)
                    ivEdit.gone()
                    ivMenuDelete.gone()
                    labelSys.visible()
                    cbName.text = engine.title
                    cbName.tag = engine.value
                    cbName.isChecked = viewModel.selectedSystem == engine.value
                    cbName.setOnClickListener { upTts(GSON.toJson(engine)) }
                }
            }
        }
    }

    private fun refreshSystems() {
        val system = viewModel.selectedSystem
        sysTtsViews.forEach { it.isChecked = system == it.tag }
    }

    protected fun upTts(tts: String) {
        ttsEngine = tts
        refreshSystems()
        adapter.notifyItemRangeChanged(adapter.getHeaderCount(), adapter.getActualItemCount())
    }

    inner class Adapter(context: Context) :
        RecyclerAdapter<HttpTTS, ItemHttpTtsBinding>(context) {

        override fun onCurrentListChanged() {
            refreshSystems()
        }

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
                cbName.tag = item
                cbName.text = item.name
                cbName.isChecked = item.id.toString() == ttsEngine
            }
        }

        override fun registerListener(holder: ItemViewHolder, binding: ItemHttpTtsBinding) {
            binding.run {
                fun current() = getItemByLayoutPosition(holder.layoutPosition)?.takeIf { it == cbName.tag }
                cbName.setOnClickListener { current()?.let { chooseHttp(it) } }
                ivEdit.setOnClickListener { current()?.let { showDialogFragment(HttpTtsEditDialog(it.id)) } }
                ivMenuDelete.setOnClickListener { current()?.let { viewModel.delete(it) } }
            }
        }

    }

}
