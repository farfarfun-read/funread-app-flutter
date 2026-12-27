package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.base.StoredRulesPane
import com.farfarfun.funread.databinding.ActivityTxtTocRuleBinding
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

class TxtTocRuleActivity : BaseActivity<ActivityTxtTocRuleBinding>() {
    override val binding by viewBinding(ActivityTxtTocRuleBinding::inflate)

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.findFragmentById(R.id.toc_rule_body) == null) {
            supportFragmentManager.beginTransaction().add(R.id.toc_rule_body, Rules()).commitNow()
        }
    }

    class Rules : StoredRulesPane("txtTocRules")
}
