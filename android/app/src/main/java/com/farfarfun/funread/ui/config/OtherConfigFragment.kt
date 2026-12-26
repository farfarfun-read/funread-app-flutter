package com.farfarfun.funread.ui.config

import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.View
import androidx.core.view.postDelayed
import androidx.fragment.app.activityViewModels
import com.jeremyliao.liveeventbus.LiveEventBus
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.AppFreezeMonitor
import com.farfarfun.funread.help.DispatchersMonitor
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.api.numberBounds
import com.farfarfun.funread.api.numberSetting
import com.farfarfun.funread.api.saveNumberSetting
import com.farfarfun.funread.receiver.SharedReceiverActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.restart
import com.farfarfun.funread.utils.showDialogFragment
import splitties.init.appCtx

/**
 * 其它设置
 */
class OtherConfigFragment : SettingsFragment(R.xml.pref_config_other, R.string.other_setting) {

    internal val viewModel by activityViewModels<ConfigViewModel>()
    private val packageManager = appCtx.packageManager
    private val componentName = ComponentName(
        appCtx,
        SharedReceiverActivity::class.java.name
    )
    private val localBookTreeSelect = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { treeUri ->
            AppConfig.defaultBookTreeUri = treeUri.toString()
        }
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        putPrefBoolean(PreferKey.processText, isProcessTextEnabled())
        super.onViewCreated(view, savedInstanceState)
    }

    private val numberTitles = mapOf(
        PreferKey.preDownloadNum to R.string.pre_download,
        PreferKey.threadCount to R.string.threads_num_title,
        PreferKey.webPort to R.string.web_port_title,
        PreferKey.bitmapCacheSize to R.string.bitmap_cache_size,
        PreferKey.imageRetainNum to R.string.image_retain_number,
        PreferKey.sourceEditMaxLine to R.string.source_edit_text_max_line
    )

    override fun action(key: String) {
        numberTitles[key]?.let { title ->
            val bounds = checkNotNull(numberBounds(key))
            NumberPickerDialog(requireContext())
                .setTitle(getString(title))
                .setMaxValue(bounds.last)
                .setMinValue(bounds.first)
                .setValue(numberSetting(key))
                .show { saveNumberSetting(key, it) }
            return
        }
        when (key) {
            PreferKey.defaultBookTreeUri -> localBookTreeSelect.launch {
                title = getString(R.string.select_book_folder)
                mode = HandleFileContract.DIR_SYS
            }

            PreferKey.cleanCache -> confirmMaintenance(Maintenance.CACHE)
            PreferKey.uploadRule -> showDialogFragment<DirectLinkUploadConfig>()
            PreferKey.checkSource -> showDialogFragment<CheckSourceConfig>()
            PreferKey.clearWebViewData -> confirmMaintenance(Maintenance.WEB)
            PreferKey.shrinkDatabase -> confirmMaintenance(Maintenance.DATABASE)
        }
    }

    override fun changed(key: String) {
        when (key) {
            PreferKey.threadCount -> postEvent(key, "")
            PreferKey.recordLog -> {
                AppConfig.recordLog = appCtx.getPrefBoolean(PreferKey.recordLog)
                LogUtils.upLevel()
                LogUtils.logDeviceInfo()
                LiveEventBus.config().enableLogger(AppConfig.recordLog)
                AppFreezeMonitor.init(appCtx)
                DispatchersMonitor.init()
            }

            PreferKey.processText -> setProcessTextEnable(prefs.getBoolean(key, true))

            PreferKey.showDiscovery, PreferKey.showRss -> postEvent(EventBus.NOTIFY_MAIN, true)
            PreferKey.language -> view?.postDelayed(1000) {
                appCtx.restart()
            }

        }
    }

    override fun description(key: String, fallback: String?) = when (key) {
        PreferKey.defaultBookTreeUri -> AppConfig.defaultBookTreeUri ?: fallback
        PreferKey.userAgent -> AppConfig.userAgent
        PreferKey.checkSource -> CheckSource.summary
        in numberTitles -> {
            val format = when (key) {
                PreferKey.preDownloadNum -> R.string.pre_download_s
                PreferKey.threadCount -> R.string.threads_num
                PreferKey.webPort -> R.string.web_port_summary
                PreferKey.bitmapCacheSize -> R.string.bitmap_cache_size_summary
                PreferKey.imageRetainNum -> R.string.image_retain_number_summary
                else -> R.string.source_edit_max_line_summary
            }
            getString(format, numberSetting(key).toString())
        }
        else -> fallback
    }

    private fun isProcessTextEnabled(): Boolean {
        return packageManager.getComponentEnabledSetting(componentName) != PackageManager.COMPONENT_ENABLED_STATE_DISABLED
    }

    private fun setProcessTextEnable(enable: Boolean) {
        if (enable) {
            packageManager.setComponentEnabledSetting(
                componentName,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP
            )
        } else {
            packageManager.setComponentEnabledSetting(
                componentName,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP
            )
        }
    }
}

internal enum class Maintenance(val title: Int, val message: Int, val run: (ConfigViewModel) -> Unit) {
    CACHE(R.string.clear_cache, R.string.sure_del, ConfigViewModel::clearCache),
    WEB(R.string.clear_webview_data, R.string.sure_del, ConfigViewModel::clearWebViewData),
    DATABASE(R.string.sure, R.string.shrink_database, ConfigViewModel::shrinkDatabase)
}
