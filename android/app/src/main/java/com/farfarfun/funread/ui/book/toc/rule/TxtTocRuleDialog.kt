package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.StoredRulesPane
import com.farfarfun.funread.utils.setLayout

class TxtTocRuleDialog() : BaseDialogFragment(R.layout.dialog_toc_regex) {
    constructor(tocRegex: String?) : this() {
        arguments = Bundle().apply { putString("tocRegex", tocRegex) }
    }

    var selectedName: String? = null
        internal set

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.8f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.toc_picker_body) == null) {
            childFragmentManager.beginTransaction().add(R.id.toc_picker_body, Rules()).commitNow()
        }
    }

    internal fun acceptRule(rule: String) {
        (activity as? CallBack)?.onTocRegexDialogResult(rule)
        dismissAllowingStateLoss()
    }

    class Rules : StoredRulesPane("txtTocRules", picker = true)

    interface CallBack {
        fun onTocRegexDialogResult(tocRegex: String) {}
    }
}
