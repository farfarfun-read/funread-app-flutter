package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.api.tocImports
import com.farfarfun.funread.data.entities.TxtTocRule

class ImportTxtTocRuleDialog() : ImportDialog<TxtTocRule, TxtTocRule>(R.string.import_txt_toc_rule, tocImports) {
    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        initSource(source, finishOnDismiss)
    }
}
