package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.ui.widget.dialog.CodeDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject

class ImportDictRuleDialog() : ImportDialog<DictRule, DictRule>(R.string.import_dict_rule), CodeDialog.Callback {

    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("source", source)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    override val viewModel by viewModels<ImportDictRuleViewModel>()
    override fun name(item: DictRule) = item.name
    override fun updated(item: DictRule, local: DictRule) = false

    override fun onCodeSave(code: String, requestId: String?) {
        requestId?.toInt()?.let {
            GSON.fromJsonObject<DictRule>(code).getOrNull()?.let { source ->
                viewModel.allSources[it] = source
                refresh(it)
            }
        }
    }
}
