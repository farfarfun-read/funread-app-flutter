package com.farfarfun.funread.ui.dict.rule

import android.os.Bundle
import com.farfarfun.funread.base.RuleEditDialog

class DictRuleEditDialog() : RuleEditDialog(toc = false) {
    constructor(name: String) : this() {
        arguments = Bundle().apply { putString("original", name) }
    }
}
