package com.farfarfun.funread.ui.association

import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.core.view.isVisible
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.databinding.DialogRecyclerViewBinding
import com.farfarfun.funread.databinding.ItemSourceImportBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible

abstract class ImportRows : BaseDialogFragment(R.layout.dialog_recycler_view) {
    private val binding by viewBinding(DialogRecyclerViewBinding::bind)
    private val host get() = this as ImportDialog<*, *>

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        binding.toolBar.apply {
            setBackgroundColor(primaryColor)
            setTitle(host.title)
            if (host.rules.groups != null) inflateMenu(if (host.source) R.menu.import_source else R.menu.import_replace)
            menu.findItem(R.id.menu_select_new_source)?.isVisible = host.book
            menu.findItem(R.id.menu_select_update_source)?.isVisible = host.book
            setOnMenuItemClickListener {
                host.action(when (it.itemId) {
                    R.id.menu_new_group -> "group"
                    R.id.menu_select_new_source -> "new"
                    R.id.menu_select_update_source -> "updated"
                    R.id.menu_keep_original_name -> "name"
                    R.id.menu_keep_group -> "keepGroup"
                    R.id.menu_keep_enable -> "enabled"
                    else -> return@setOnMenuItemClickListener false
                })
                true
            }
        }
        binding.recyclerView.layoutManager = LinearLayoutManager(requireContext())
        binding.recyclerView.adapter = Rows()
        binding.tvCancel.visible()
        binding.tvCancel.setOnClickListener { host.action("cancel") }
        binding.tvOk.visible()
        binding.tvOk.setOnClickListener { host.action("ok") }
        binding.tvFooterLeft.setOnClickListener { host.action("all") }
    }

    @Suppress("NotifyDataSetChanged")
    internal fun render(index: Int?) {
        binding.toolBar.menu.apply {
            findItem(R.id.menu_new_group)?.title = host.groupLabel
            findItem(R.id.menu_keep_original_name)?.isChecked = AppConfig.importKeepName
            findItem(R.id.menu_keep_group)?.isChecked = AppConfig.importKeepGroup
            findItem(R.id.menu_keep_enable)?.isChecked = AppConfig.importKeepEnable
        }
        binding.tvOk.isEnabled = !host.model.busy && host.model.rows.isNotEmpty()
        binding.tvCancel.isEnabled = isCancelable
        binding.tvFooterLeft.isVisible = host.model.rows.isNotEmpty()
        binding.tvFooterLeft.text = host.countLabel
        binding.tvMsg.text = host.message
        binding.tvMsg.isVisible = host.message != null
        if (host.model.busy) binding.rotateLoading.visible() else binding.rotateLoading.gone()
        binding.recyclerView.adapter?.let { if (index == null) it.notifyDataSetChanged() else it.notifyItemChanged(index) }
    }

    private class Holder(val item: ItemSourceImportBinding) : RecyclerView.ViewHolder(item.root)

    private inner class Rows : RecyclerView.Adapter<Holder>() {
        override fun getItemCount() = host.model.rows.size

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
            val item = ItemSourceImportBinding.inflate(LayoutInflater.from(parent.context), parent, false)
            val holder = Holder(item)
            item.cbSourceName.setOnUserCheckedChangeListener { host.toggle(holder.bindingAdapterPosition) }
            item.root.setOnClickListener { host.toggle(holder.bindingAdapterPosition) }
            item.tvOpen.setOnClickListener { host.open(holder.bindingAdapterPosition) }
            return holder
        }

        override fun onBindViewHolder(holder: Holder, position: Int) {
            val row = host.model.rows[position]
            holder.item.cbSourceName.isChecked = row.selected
            holder.item.cbSourceName.text = row.name
            holder.item.tvSourceState.text = row.state
        }
    }
}
