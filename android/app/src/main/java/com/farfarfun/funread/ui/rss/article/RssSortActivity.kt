@file:Suppress("DEPRECATION")

package com.farfarfun.funread.ui.rss.article

import android.content.Intent
import android.os.Bundle
import androidx.activity.viewModels
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentStatePagerAdapter
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.databinding.ActivityRssArtivlesBinding
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.farfarfun.funread.api.saveSourceVariable
import com.farfarfun.funread.ui.widget.dialog.VariableDialog
import com.farfarfun.funread.utils.*
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class RssSortActivity : VMBaseActivity<ActivityRssArtivlesBinding, RssSortViewModel>(),
    VariableDialog.Callback {

    override val binding by viewBinding(ActivityRssArtivlesBinding::inflate)
    override val viewModel by viewModels<RssSortViewModel>()
    private val adapter by lazy { TabFragmentPageAdapter() }
    private lateinit var header: RssHeader
    private val sortList = mutableListOf<Pair<String, String>>()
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
        binding.viewPager.adapter = adapter
        header = RssHeader(this, binding)
        viewModel.tabs.observe(this) { tabs ->
            val selected = restoredTab ?: sortList.getOrNull(binding.viewPager.currentItem)
            restoredTab = null
            sortList.clear()
            sortList.addAll(tabs)
            adapter.notifyDataSetChanged()
            val index = selected?.let { tabs.indexOf(it) } ?: -1
            if (index >= 0) binding.viewPager.setCurrentItem(index, false)
            header.update(viewModel.rssSource?.sourceName, tabs)
        }
        if (viewModel.feed == null) viewModel.initData(intent.getStringExtra("url"))
    }

    override fun onSaveInstanceState(outState: Bundle) {
        (restoredTab ?: sortList.getOrNull(binding.viewPager.currentItem))?.let {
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
        header.showMenu(actions)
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

    private inner class TabFragmentPageAdapter :
        FragmentStatePagerAdapter(supportFragmentManager, BEHAVIOR_RESUME_ONLY_CURRENT_FRAGMENT) {

        override fun getItemPosition(`object`: Any): Int {
            return POSITION_NONE
        }

        override fun getPageTitle(position: Int): CharSequence {
            return sortList[position].first
        }

        override fun getItem(position: Int): Fragment {
            val sort = sortList[position]
            return RssArticlesFragment(sort.first, sort.second)
        }

        override fun getCount(): Int {
            return sortList.size
        }
    }
}
