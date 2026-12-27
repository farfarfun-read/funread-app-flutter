package com.farfarfun.funread.ui.dict.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.base.StoredRulesPane

class DictRuleActivity : BaseActivity(paneId = R.id.dict_rule_body) {

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.findFragmentById(R.id.dict_rule_body) == null) {
            supportFragmentManager.beginTransaction().add(R.id.dict_rule_body, Rules()).commitNow()
        }
    }

    class Rules : StoredRulesPane("dictRules")
}
