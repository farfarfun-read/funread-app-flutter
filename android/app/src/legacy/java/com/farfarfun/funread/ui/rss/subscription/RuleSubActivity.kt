package com.farfarfun.funread.ui.rss.subscription

import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import androidx.core.view.isGone
import androidx.lifecycle.lifecycleScope
import androidx.recyclerview.widget.ItemTouchHelper
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.deleteSubscription
import com.farfarfun.funread.api.reorderSubscriptions
import com.farfarfun.funread.api.ruleSubscriptionChanges
import com.farfarfun.funread.api.ruleSubscriptions
import com.farfarfun.funread.api.saveSubscription
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.databinding.ActivityRuleSubBinding
import com.farfarfun.funread.databinding.DialogRuleSubEditBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.ui.association.ImportBookSourceDialog
import com.farfarfun.funread.ui.association.ImportReplaceRuleDialog
import com.farfarfun.funread.ui.association.ImportRssSourceDialog
import com.farfarfun.funread.ui.widget.recycler.ItemTouchCallback
import com.farfarfun.funread.utils.applyNavigationBarPadding
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

/**
 * 规则订阅界面
 */
class RuleSubActivity : BaseActivity<ActivityRuleSubBinding>(),
    RuleSubAdapter.Callback {

    override val binding by viewBinding(ActivityRuleSubBinding::inflate)
    private val adapter by lazy { RuleSubAdapter(this, this) }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initView()
        initData()
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.source_subscription, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_add -> {
                edit(null)
            }
        }
        return super.onCompatOptionsItemSelected(item)
    }

    private fun initView() {
        binding.recyclerView.adapter = adapter
        binding.recyclerView.applyNavigationBarPadding()
        val itemTouchCallback = ItemTouchCallback(adapter)
        itemTouchCallback.isCanDrag = true
        ItemTouchHelper(itemTouchCallback).attachToRecyclerView(binding.recyclerView)
    }

    private fun initData() {
        lifecycleScope.launch {
            ruleSubscriptionChanges().catch {
                AppLog.put("规则订阅界面获取数据失败\n${it.localizedMessage}", it)
            }.flowOn(IO).conflate().collect {
                binding.tvEmptyMsg.isGone = it.isNotEmpty()
                adapter.setItems(it)
            }
        }
    }

    override fun openSubscription(ruleSub: RuleSub) {
        when (ruleSub.type) {
            0 -> showDialogFragment(
                ImportBookSourceDialog(ruleSub.url)
            )
            1 -> showDialogFragment(
                ImportRssSourceDialog(ruleSub.url)
            )
            2 -> showDialogFragment(
                ImportReplaceRuleDialog(ruleSub.url)
            )
        }
    }

    override fun editSubscription(ruleSub: RuleSub) = edit(ruleSub.copy())

    private fun edit(before: RuleSub?) {
        val ruleSub = before ?: RuleSub()
        alert(R.string.rule_subscription) {
            val alertBinding = DialogRuleSubEditBinding.inflate(layoutInflater).apply {
                spType.setSelection(ruleSub.type.takeIf { it in 0 until spType.count } ?: 0)
                etName.setText(ruleSub.name)
                etUrl.setText(ruleSub.url)
            }
            customView { alertBinding.root }
            okButton {
                val type = alertBinding.spType.selectedItemPosition
                val name = alertBinding.etName.text.toString()
                val url = alertBinding.etUrl.text.toString()
                write { saveSubscription(before, name, url, type) }
            }
            cancelButton()
        }
    }

    private fun write(block: () -> Unit) {
        lifecycleScope.launch(IO) {
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                toastOnUi(e.localizedMessage.orEmpty())
            }
        }
    }

    override fun delSubscription(ruleSub: RuleSub) {
        write { deleteSubscription(ruleSub) }
    }

    override fun updateSourceSub(vararg ruleSub: RuleSub) {
        val orders = ruleSub.associate { it.id to it.customOrder }
        write { reorderSubscriptions(orders) }
    }

    override fun upOrder() {
        write {
            reorderSubscriptions(ruleSubscriptions().mapIndexed { index, row -> row.id to index + 1 }.toMap())
        }
    }
}
