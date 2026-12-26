package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.api.replaceImports
import com.farfarfun.funread.data.entities.ReplaceRule

class ImportReplaceRuleDialog() : ImportDialog<ReplaceRule, ReplaceRule>(R.string.import_replace_rule, replaceImports) {
    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        initSource(source, finishOnDismiss)
    }
}
