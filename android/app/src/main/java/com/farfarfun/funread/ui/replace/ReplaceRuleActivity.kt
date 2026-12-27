package com.farfarfun.funread.ui.replace

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.base.StoredRulesPane
import com.farfarfun.funread.databinding.ActivityReplaceRuleBinding
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

class ReplaceRuleActivity : BaseActivity<ActivityReplaceRuleBinding>() {
    override val binding by viewBinding(ActivityReplaceRuleBinding::inflate)

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.findFragmentById(R.id.replace_rule_body) == null) {
            supportFragmentManager.beginTransaction().add(R.id.replace_rule_body, Rules()).commitNow()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        Coroutine.async { ContentProcessor.upReplaceRules() }
    }

    class Rules : StoredRulesPane("replace_rules")
}
