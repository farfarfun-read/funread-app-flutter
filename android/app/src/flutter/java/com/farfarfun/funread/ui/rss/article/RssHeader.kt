package com.farfarfun.funread.ui.rss.article

import androidx.appcompat.widget.PopupMenu
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.updateLayoutParams
import androidx.core.view.updatePadding
import androidx.viewpager.widget.ViewPager
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.databinding.ActivityRssArtivlesBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import io.flutter.plugin.common.MethodCall
import kotlin.math.roundToInt

internal const val flutterRssHeader = true

internal class RssHeader(private val host: RssSortActivity, private val binding: ActivityRssArtivlesBinding) {
    private val manager = host.supportFragmentManager
    private val pane = manager.findFragmentById(R.id.rss_header) as? RssHeaderPane ?: RssHeaderPane().also {
        manager.beginTransaction().add(R.id.rss_header, it).commitNow()
    }
    private var revision = 0

    init {
        binding.root.setBackgroundColor(host.primaryColor)
        binding.root.setOnApplyWindowInsetsListenerCompat { root, insets ->
            root.updatePadding(top = insets.getInsets(WindowInsetsCompat.Type.systemBars()).top)
            insets
        }
        pane.onTab = { index, generation ->
            if (revision == generation && index in 0 until (binding.viewPager.adapter?.count ?: 0)) {
                binding.viewPager.currentItem = index
            }
        }
        binding.viewPager.addOnPageChangeListener(object : ViewPager.SimpleOnPageChangeListener() {
            override fun onPageSelected(position: Int) = pane.selected(position)
        })
    }

    fun update(title: String?, tabs: List<Pair<String, String>>) {
        binding.rssHeader.updateLayoutParams {
            height = ((if (tabs.size > 1) 104 else 56) * host.resources.displayMetrics.density).roundToInt()
        }
        revision++
        pane.update(title.orEmpty(), tabs.map { it.first }, binding.viewPager.currentItem, revision)
    }

    fun showMenu() {
        val opened = host.intent
        val version = revision
        val menu = PopupMenu(host, binding.root).menu
        host.populateRssMenu(menu)
        val items = (0 until menu.size()).map { menu.getItem(it) }.filter { it.isVisible && it.isEnabled }
        host.chooseOption(R.string.more_menu, items.map { it.title.toString() }) { index ->
            if (host.intent === opened && version == revision) {
                items.getOrNull(index)?.let(host::onCompatOptionsItemSelected)
            }
        }
    }
}

class RssHeaderPane : ReaderPane("rssSort") {
    internal var onTab: ((Int, Int) -> Unit)? = null
    private var ready = false
    private var state = emptyMap<String, Any>()
    override val labels = mapOf("more" to R.string.more_menu)
    override fun shouldAttachEngineToActivity() = false

    override fun settings(): Map<String, Any> {
        ready = true
        return mapOf("state" to state, "ink" to AppConfig.isEInkMode)
    }

    fun update(title: String, tabs: List<String>, index: Int, revision: Int) {
        state = mapOf("title" to title, "tabs" to tabs, "index" to index, "revision" to revision)
        if (ready) channel.invokeMethod("update", state)
    }

    fun selected(index: Int) {
        if (state["index"] == index) return
        state = state + ("index" to index)
        if (ready) channel.invokeMethod("update", state)
    }

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "back" -> requireActivity().supportFinishAfterTransition()
            "more" -> requireActivity().openOptionsMenu()
            "tab" -> onTab?.invoke(checkNotNull(call.argument<Int>("index")), checkNotNull(call.argument<Int>("revision")))
        }
    }

    override fun onDestroyView() {
        ready = false
        onTab = null
        super.onDestroyView()
    }
}
