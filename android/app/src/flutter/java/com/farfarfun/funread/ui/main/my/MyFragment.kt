package com.farfarfun.funread.ui.main.my

import android.content.SharedPreferences
import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.base.preferenceRows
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
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.observeEventSticky
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall

class MyFragment() : ReaderTab("my"), SharedPreferences.OnSharedPreferenceChangeListener {
    constructor(position: Int) : this() {
        requireArguments().putInt("position", position)
    }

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
            PreferKey.webService -> {
                val enabled = getPrefBoolean(PreferKey.webService)
                if (enabled != WebService.isRun) {
                    if (enabled) WebService.start(requireContext()) else WebService.stop(requireContext())
                }
            }
        }
    }

    private fun serviceState() = mapOf("running" to WebService.isRun, "address" to WebService.hostAddress)

    override fun settings(): Map<String, Any> {
        return mapOf(
            "rows" to requireContext().preferenceRows(R.xml.pref_main), "service" to serviceState(),
            "theme" to (getPrefString(PreferKey.themeMode) ?: "0"),
            "choices" to resources.getStringArray(R.array.theme_mode).toList(),
            "values" to resources.getStringArray(R.array.theme_mode_v).toList()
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
                require(mode in resources.getStringArray(R.array.theme_mode_v))
                putPrefString(PreferKey.themeMode, mode)
                view?.post { context?.let { ThemeConfig.applyDayNight(it) } }
            }
            "webService" -> putPrefBoolean(PreferKey.webService, call.arguments as Boolean)
            "copy" -> if (WebService.isRun) requireContext().sendToClip(WebService.hostAddress)
            "open" -> if (WebService.isRun) requireContext().openUrl(WebService.hostAddress)
            else -> error("Unknown preference")
        }
        return null
    }
}
