package com.farfarfun.funread.ui.rss.article

import android.content.Intent
import android.os.Bundle
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.databinding.ActivityRssArticlesBinding
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.farfarfun.funread.api.saveSourceVariable
import com.farfarfun.funread.ui.widget.dialog.VariableDialog
import com.farfarfun.funread.utils.*
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class RssSortActivity : VMBaseActivity<ActivityRssArticlesBinding, RssSortViewModel>(),
    VariableDialog.Callback {

    override val binding by viewBinding(ActivityRssArticlesBinding::inflate)
    override val viewModel by viewModels<RssSortViewModel>()
    private lateinit var header: RssHeaderPane
    internal var selectedTab = 0
        private set
    private var tabs = emptyList<Pair<String, String>>()
    private var restoredTab: Pair<String, String>? = null
    private val editSourceResult = registerForActivityResult(
        StartActivityContract(RssSourceEditActivity::class.java)
    ) {
        if (it.resultCode == RESULT_OK) {
            it.data?.getStringExtra("sourceUrl")?.let { origin -> intent.putExtra("url", origin) }
            viewModel.initData(intent.getStringExtra("url"))
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        savedInstanceState?.getString("rssTabUrl")?.let {
            restoredTab = savedInstanceState.getString("rssTabName").orEmpty() to it
        }
        header = supportFragmentManager.findFragmentById(R.id.rss_articles) as? RssHeaderPane
            ?: RssHeaderPane().also {
                supportFragmentManager.beginTransaction().replace(R.id.rss_articles, it).commitNow()
            }
        viewModel.tabs.observe(this) { updated ->
            val selected = restoredTab ?: tabs.getOrNull(selectedTab)
            restoredTab = null
            tabs = updated
            selectedTab = selected?.let { tabs.indexOf(it) }?.takeIf { it >= 0 } ?: 0
            header.update(viewModel.rssSource?.sourceName.orEmpty(), tabs, selectedTab)
        }
        if (viewModel.feed == null) viewModel.initData(intent.getStringExtra("url"))
    }

    override fun onSaveInstanceState(outState: Bundle) {
        (restoredTab ?: tabs.getOrNull(selectedTab))?.let {
            outState.putString("rssTabName", it.first)
            outState.putString("rssTabUrl", it.second)
        }
        super.onSaveInstanceState(outState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        restoredTab = null
        setIntent(intent)
        viewModel.initData(intent.getStringExtra("url"))
    }

    override fun openOptionsMenu() {
        if (!::header.isInitialized) return
        val source = viewModel.rssSource
        val actions = linkedMapOf<Int, () -> Unit>()
        if (!source?.loginUrl.isNullOrBlank()) {
            actions[R.string.login] = {
                startActivity<SourceLoginActivity> {
                    putExtra("type", "rssSource")
                    putExtra("key", source?.sourceUrl)
                }
            }
        }
        actions[R.string.refresh_sort] = { viewModel.initData(intent.getStringExtra("url"), refresh = true) }
        actions[R.string.set_source_variable] = ::setSourceVariable
        actions[R.string.edit_source] = {
            source?.sourceUrl?.let { url -> editSourceResult.launch { putExtra("sourceUrl", url) } }
        }
        actions[R.string.switchLayout] = { viewModel.switchLayout() }
        actions[R.string.read_record] = { showDialogFragment<ReadRecordDialog>() }
        actions[R.string.clear] = { viewModel.clearArticles() }
        val opened = intent
        val revision = header.revision
        chooseOption(R.string.more_menu, actions.keys.map { getString(it) }) { index ->
            if (intent === opened && revision == header.revision) actions.values.elementAtOrNull(index)?.invoke()
        }
    }

    private fun setSourceVariable() {
        lifecycleScope.launch {
            val source = viewModel.rssSource
            if (source == null) {
                toastOnUi("源不存在")
                return@launch
            }
            val comment =
                source.getDisplayVariableComment("源变量可在js中通过source.getVariable()获取")
            val variable = withContext(Dispatchers.IO) { source.getVariable() }
            if (source !== viewModel.rssSource || supportFragmentManager.isStateSaved) return@launch
            showDialogFragment(
                VariableDialog(
                    getString(R.string.set_source_variable),
                    source.getKey(),
                    variable,
                    comment
                )
            )
        }
    }

    override fun setVariable(key: String, variable: String?) {
        viewModel.rssSource.saveSourceVariable(key, variable)
    }

    internal fun selectTab(index: Int) {
        if (index !in tabs.indices || index == selectedTab) return
        selectedTab = index
        header.select(tabs, index)
    }
}
