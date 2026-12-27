package com.farfarfun.funread.ui.main.my

import android.content.SharedPreferences
import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.base.settingsLayout
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.about.ReadRecordActivity
import com.farfarfun.funread.ui.book.bookmark.AllBookmarkActivity
import com.farfarfun.funread.ui.book.source.manage.BookSourceActivity
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleActivity
import com.farfarfun.funread.ui.config.ConfigActivity
import com.farfarfun.funread.ui.config.ConfigTag
import com.farfarfun.funread.ui.dict.rule.DictRuleActivity
import com.farfarfun.funread.ui.file.FileManageActivity
import com.farfarfun.funread.ui.replace.ReplaceRuleActivity
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.observeEventSticky
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall

class MyFragment : ReaderTab(), SharedPreferences.OnSharedPreferenceChangeListener {
    override val labels = mapOf("title" to R.string.my, "help" to R.string.help)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        putPrefBoolean(PreferKey.webService, WebService.isRun)
        observeEventSticky<String>(EventBus.WEB_SERVICE) {
            putPrefBoolean(PreferKey.webService, WebService.isRun)
            channel.invokeMethod("service", serviceState())
        }
    }

    override fun onResume() {
        super.onResume()
        requireContext().defaultSharedPreferences.registerOnSharedPreferenceChangeListener(this)
        channel.invokeMethod("service", serviceState())
    }

    override fun onPause() {
        requireContext().defaultSharedPreferences.unregisterOnSharedPreferenceChangeListener(this)
        super.onPause()
    }

    override fun onSharedPreferenceChanged(prefs: SharedPreferences?, key: String?) {
        when (key) {
            "recordLog" -> LogUtils.upLevel()
        }
    }

    private fun serviceState() = mapOf("running" to WebService.isRun, "address" to WebService.hostAddress)

    private val items by lazy { requireContext().settingsLayout("main") }
    private val theme get() = items.single { it.key == PreferKey.themeMode }

    override fun settings(): Map<String, Any> {
        return mapOf(
            "rows" to items.map { it.row(requireContext()) }, "service" to serviceState(),
            "theme" to (getPrefString(PreferKey.themeMode) ?: "0"),
            "choices" to theme.entries,
            "values" to theme.values
        )
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "help" -> showHelp("appHelp")
            "bookSourceManage" -> startActivity<BookSourceActivity>()
            "replaceManage" -> startActivity<ReplaceRuleActivity>()
            "dictRuleManage" -> startActivity<DictRuleActivity>()
            "txtTocRuleManage" -> startActivity<TxtTocRuleActivity>()
            "bookmark" -> startActivity<AllBookmarkActivity>()
            "setting" -> startActivity<ConfigActivity> { putExtra("configTag", ConfigTag.OTHER_CONFIG) }
            "web_dav_setting" -> startActivity<ConfigActivity> { putExtra("configTag", ConfigTag.BACKUP_CONFIG) }
            "theme_setting" -> startActivity<ConfigActivity> { putExtra("configTag", ConfigTag.THEME_CONFIG) }
            "fileManage" -> startActivity<FileManageActivity>()
            "readRecord" -> startActivity<ReadRecordActivity>()
            "about" -> startActivity<AboutActivity>()
            "exit" -> activity?.finish()
            "themeMode" -> {
                val mode = call.arguments as String
                require(theme.accepts("choose", mode))
                putPrefString(PreferKey.themeMode, mode)
                requireActivity().window.decorView.post { context?.let { ThemeConfig.applyDayNight(it) } }
            }
            "webService" -> if (call.arguments as Boolean) {
                WebService.start(requireContext())
            } else {
                WebService.stop(requireContext())
            }
            "copy" -> if (WebService.hostAddress.isNotEmpty()) requireContext().sendToClip(WebService.hostAddress)
            "open" -> if (WebService.hostAddress.isNotEmpty()) requireContext().openUrl(WebService.hostAddress)
            else -> error("Unknown preference")
        }
        return null
    }
}
