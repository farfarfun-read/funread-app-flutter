package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.base.StoredRulesPane

class TxtTocRuleActivity : BaseActivity(paneId = R.id.toc_rule_body) {

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.findFragmentById(R.id.toc_rule_body) == null) {
            supportFragmentManager.beginTransaction().add(R.id.toc_rule_body, Rules()).commitNow()
        }
    }

    class Rules : StoredRulesPane("txtTocRules")
}
