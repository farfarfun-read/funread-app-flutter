package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import com.farfarfun.funread.base.RuleEditDialog

class TxtTocRuleEditDialog() : RuleEditDialog(toc = true) {
    constructor(id: Long?) : this() {
        arguments = Bundle().apply { putString("original", id?.toString()) }
    }
}
