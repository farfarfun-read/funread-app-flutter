package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.TxtTocRule

class ImportTxtTocRuleDialog() : ImportDialog<TxtTocRule, TxtTocRule>(R.string.import_txt_toc_rule) {

    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("source", source)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    override val viewModel by viewModels<ImportTxtTocRuleViewModel>()
    override fun name(item: TxtTocRule) = item.name
    override fun updated(item: TxtTocRule, local: TxtTocRule) = item != local
}
