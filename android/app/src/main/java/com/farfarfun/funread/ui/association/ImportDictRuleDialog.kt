package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.api.dictImports
import com.farfarfun.funread.data.entities.DictRule

class ImportDictRuleDialog() : ImportDialog<DictRule, DictRule>(R.string.import_dict_rule, dictImports) {
    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        initSource(source, finishOnDismiss)
    }
}
