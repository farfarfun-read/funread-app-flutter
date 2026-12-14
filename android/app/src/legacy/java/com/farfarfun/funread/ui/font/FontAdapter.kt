package com.farfarfun.funread.ui.font

import android.content.Context
import android.view.ViewGroup
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogFontSelectBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.databinding.ItemFontBinding
import com.farfarfun.funread.utils.*

class FontAdapter(context: Context, curFilePath: String, val callBack: FontSelectDialog) :
    RecyclerAdapter<FileDoc, ItemFontBinding>(context) {

    private val curName = fontName(curFilePath)

    override fun getViewBinding(parent: ViewGroup): ItemFontBinding {
        return ItemFontBinding.inflate(inflater, parent, false)
    }

    override fun convert(
        holder: ItemViewHolder,
        binding: ItemFontBinding,
        item: FileDoc,
        payloads: MutableList<Any>
    ) {
        binding.run {
            tvFont.typeface = context.fontPreview(item)
            tvFont.text = item.name
            root.setOnClickListener { callBack.onFontSelect(item) }
            if (item.name == curName) {
                ivChecked.visible()
            } else {
                ivChecked.invisible()
            }
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ItemFontBinding) {
        holder.itemView.setOnClickListener {
            getItem(holder.layoutPosition)?.let {
                callBack.onFontSelect(it)
            }
        }
    }

    companion object {
        val layout = R.layout.dialog_font_select

        fun attach(dialog: FontSelectDialog, current: String): FontAdapter {
            val context = dialog.requireContext()
            val binding = DialogFontSelectBinding.bind(dialog.requireView())
            binding.toolBar.run {
                setBackgroundColor(context.primaryColor)
                setTitle(R.string.select_font)
                inflateMenu(R.menu.font_select)
                menu.applyTint(context)
                setOnMenuItemClickListener { item ->
                    when (item.itemId) {
                        R.id.menu_default -> dialog.alert(titleResource = R.string.system_typeface) {
                            items(dialog.resources.getStringArray(R.array.system_typefaces).toList()) { _, i ->
                                dialog.selectSystem(i)
                            }
                        }
                        R.id.menu_other -> dialog.openFolder()
                    }
                    true
                }
            }
            binding.recyclerView.layoutManager = LinearLayoutManager(context)
            return FontAdapter(context, current, dialog).also { binding.recyclerView.adapter = it }
        }
    }
}
