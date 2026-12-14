package com.farfarfun.funread.base

import android.annotation.SuppressLint
import android.widget.EditText
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.widget.recycler.NoChildScrollLinearLayoutManager
import com.farfarfun.funread.utils.setEdgeEffectColor
import android.text.Editable
import android.text.TextWatcher
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.ItemSourceEditBinding
import com.farfarfun.funread.databinding.ItemSourceEditCheckBoxBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.code.addJsPattern
import com.farfarfun.funread.ui.widget.code.addJsonPattern
import com.farfarfun.funread.ui.widget.code.addFunReadPattern
import com.farfarfun.funread.ui.widget.text.EditEntity
import com.farfarfun.funread.utils.isTrue

class SourceFields(private val recycler: RecyclerView) : RecyclerView.Adapter<RecyclerView.ViewHolder>() {
    companion object {
        fun attach(activity: FragmentActivity, recycler: RecyclerView) = SourceFields(recycler).also {
            recycler.setEdgeEffectColor(activity.primaryColor)
            recycler.layoutManager = NoChildScrollLinearLayoutManager(activity)
            recycler.adapter = it
        }
    }

    private val input get() = recycler.rootView.findFocus() as? EditText
    val focusedKey get() = input?.getTag(R.id.tag) as? String

    fun insert(text: String) {
        val view = input ?: return
        val start = view.selectionStart
        val end = view.selectionEnd
        val edit = view.editableText
        if (start < 0 || start >= edit.length) edit.append(text)
        else edit.replace(minOf(start, end), maxOf(start, end), text)
    }


    val editEntityMaxLine = AppConfig.sourceEditMaxLine

    var editEntities: ArrayList<EditEntity> = ArrayList()
        @SuppressLint("NotifyDataSetChanged")
        set(value) {
            field = value
            notifyDataSetChanged()
            recycler.scrollToPosition(0)
        }

    override fun getItemViewType(position: Int): Int {
        val item = editEntities[position]
        return item.viewType
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): RecyclerView.ViewHolder {
        return when (viewType) {
            EditEntity.ViewType.checkBox -> {
                val binding = ItemSourceEditCheckBoxBinding
                    .inflate(LayoutInflater.from(parent.context), parent, false)
                CheckBoxViewHolder(binding)
            }

            else -> {
                val binding = ItemSourceEditBinding
                    .inflate(LayoutInflater.from(parent.context), parent, false)
                binding.editText.addFunReadPattern()
                binding.editText.addJsonPattern()
                binding.editText.addJsPattern()
                EditTextViewHolder(binding)
            }
        }
    }

    override fun onBindViewHolder(holder: RecyclerView.ViewHolder, position: Int) {
        when (holder) {
            is CheckBoxViewHolder -> holder.bind(editEntities[position])
            is EditTextViewHolder -> holder.bind(editEntities[position])
        }
    }

    override fun getItemCount(): Int {
        return editEntities.size
    }

    inner class EditTextViewHolder(val binding: ItemSourceEditBinding) :
        RecyclerView.ViewHolder(binding.root) {

        fun bind(editEntity: EditEntity) = binding.run {
            editText.setTag(R.id.tag, editEntity.key)
            editText.maxLines = editEntityMaxLine
            if (editText.getTag(R.id.tag1) == null) {
                val listener = object : View.OnAttachStateChangeListener {
                    override fun onViewAttachedToWindow(v: View) {
                        editText.isCursorVisible = false
                        editText.isCursorVisible = true
                        editText.isFocusable = true
                        editText.isFocusableInTouchMode = true
                    }

                    override fun onViewDetachedFromWindow(v: View) {

                    }
                }
                editText.addOnAttachStateChangeListener(listener)
                editText.setTag(R.id.tag1, listener)
            }
            editText.getTag(R.id.tag2)?.let {
                if (it is TextWatcher) {
                    editText.removeTextChangedListener(it)
                }
            }
            editText.setText(editEntity.value)
            textInputLayout.hint = editEntity.hint
            val textWatcher = object : TextWatcher {
                override fun beforeTextChanged(
                    s: CharSequence,
                    start: Int,
                    count: Int,
                    after: Int
                ) {

                }

                override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) {

                }

                override fun afterTextChanged(s: Editable?) {
                    editEntity.value = (s?.toString())
                }
            }
            editText.addTextChangedListener(textWatcher)
            editText.setTag(R.id.tag2, textWatcher)
        }
    }

    class CheckBoxViewHolder(val binding: ItemSourceEditCheckBoxBinding) :
        RecyclerView.ViewHolder(binding.root) {

        fun bind(editEntity: EditEntity) = binding.run {
            checkBox.text = editEntity.hint
            checkBox.isChecked = editEntity.value.isTrue()
            checkBox.setOnUserCheckedChangeListener { isChecked ->
                editEntity.value = isChecked.toString()
            }
        }

    }


}
