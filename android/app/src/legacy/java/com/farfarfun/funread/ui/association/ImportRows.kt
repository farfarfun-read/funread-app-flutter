package com.farfarfun.funread.ui.association

import android.annotation.SuppressLint
import android.view.LayoutInflater
import android.view.ViewGroup
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.databinding.ItemSourceImportBinding

class ImportRows(private val host: ImportDialog<*, *>) : RecyclerView.Adapter<ImportRows.Holder>() {
    companion object {
        fun attach(dialog: ImportDialog<*, *>) = ImportRows(dialog).also {
            dialog.binding.recyclerView.layoutManager = LinearLayoutManager(dialog.requireContext())
            dialog.binding.recyclerView.adapter = it
        }
    }

    class Holder(val binding: ItemSourceImportBinding) : RecyclerView.ViewHolder(binding.root)

    private var count = 0
    override fun getItemCount() = count

    @SuppressLint("NotifyDataSetChanged")
    fun refresh(index: Int?) {
        count = host.selected.size
        if (index == null) notifyDataSetChanged() else notifyItemChanged(index)
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
        val binding = ItemSourceImportBinding.inflate(LayoutInflater.from(parent.context), parent, false)
        val holder = Holder(binding)
        fun withItem(action: (Int) -> Unit) {
            val index = holder.bindingAdapterPosition
            if (index in 0 until count) action(index)
        }
        binding.cbSourceName.setOnUserCheckedChangeListener { withItem(host::toggle) }
        binding.root.setOnClickListener { withItem(host::toggle) }
        binding.tvOpen.setOnClickListener { withItem(host::open) }
        return holder
    }

    override fun onBindViewHolder(holder: Holder, position: Int) {
        val (name, state) = host.label(position)
        holder.binding.cbSourceName.isChecked = host.selected[position]
        holder.binding.cbSourceName.text = name
        holder.binding.tvSourceState.text = state
    }
}
