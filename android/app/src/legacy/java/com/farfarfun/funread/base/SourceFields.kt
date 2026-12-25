package com.farfarfun.funread.base

import com.farfarfun.funread.api.SourceOptions
import android.annotation.SuppressLint
import android.widget.EditText
import android.widget.CheckBox
import android.widget.Spinner
import com.google.android.material.tabs.TabLayout
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.backgroundColor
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
import com.farfarfun.funread.ui.widget.keyboard.installKeyboard
import com.farfarfun.funread.databinding.ItemSourceEditBinding
import com.farfarfun.funread.databinding.ItemSourceEditCheckBoxBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.code.addJsPattern
import com.farfarfun.funread.ui.widget.code.addJsonPattern
import com.farfarfun.funread.ui.widget.code.addFunReadPattern
import com.farfarfun.funread.ui.widget.text.EditEntity
import com.farfarfun.funread.utils.isTrue

class SourceFields private constructor(private val activity: FragmentActivity) : RecyclerView.Adapter<RecyclerView.ViewHolder>() {
    companion object {
        fun attach(activity: FragmentActivity) = SourceFields(activity).also {
            activity.installKeyboard(activity.findViewById<ViewGroup>(android.R.id.content).getChildAt(0))
        }
    }

    private val recycler = checkNotNull(activity.findViewById<RecyclerView>(R.id.recycler_view))
    private val tabs = checkNotNull(activity.findViewById<TabLayout>(R.id.tab_layout))
    private val editor = activity as SourceEditor
    private val enabled = checkNotNull(activity.findViewById<CheckBox>(R.id.cb_is_enable))
    private val extra = checkNotNull(activity.findViewById<CheckBox>(if (editor.rssEditor) R.id.cb_single_url else R.id.cb_is_enable_explore))
    private val cookies = checkNotNull(activity.findViewById<CheckBox>(R.id.cb_is_enable_cookie))
    private val type = activity.findViewById<Spinner>(R.id.sp_type)

    internal val options get() = SourceOptions(enabled.isChecked, extra.isChecked, cookies.isChecked,
        type?.selectedItemPosition ?: 0)

    internal fun resetOptions(value: SourceOptions) {
        enabled.isChecked = value.enabled
        extra.isChecked = value.explore
        cookies.isChecked = value.cookies
        type?.setSelection(value.type)
        tabs.selectTab(tabs.getTabAt(0))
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

    init {
        recycler.setEdgeEffectColor(activity.primaryColor)
        recycler.layoutManager = NoChildScrollLinearLayoutManager(activity)
        recycler.adapter = this
        activity.sourceTabs(editor.rssEditor).forEach { tabs.addTab(tabs.newTab().setText(it)) }
        tabs.setBackgroundColor(activity.backgroundColor)
        tabs.setSelectedTabIndicatorColor(activity.accentColor)
        tabs.addOnTabSelectedListener(object : TabLayout.OnTabSelectedListener {
            override fun onTabReselected(tab: TabLayout.Tab) = Unit
            override fun onTabUnselected(tab: TabLayout.Tab) = Unit
            override fun onTabSelected(tab: TabLayout.Tab) = editor.selectEditorTab(tab.position)
        })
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
