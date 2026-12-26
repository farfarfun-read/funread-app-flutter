package com.farfarfun.funread.ui.book.read.config

import android.content.SharedPreferences
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import kotlinx.coroutines.launch
import com.farfarfun.funread.base.BasePrefDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.help.IntentHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.TintHelper
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall
import org.xmlpull.v1.XmlPullParser

class ReadAloudConfigDialog : BasePrefDialogFragment() {
    override fun onStart() {
        super.onStart()
        dialog?.window?.setBackgroundDrawableResource(R.color.transparent)
        resize(requireActivity().windowManager.windowSize.heightPixels)
    }

    private fun resize(height: Int) {
        setLayout(0.9f, height.coerceAtMost(requireActivity().windowManager.windowSize.heightPixels))
    }

    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, state: Bundle?) =
        inflater.inflate(R.layout.dialog_flutter_content, container, false)

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        if (childFragmentManager.findFragmentById(view.id) == null) {
            childFragmentManager.beginTransaction().add(view.id, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("aloudConfig"), SpeakEngineDialog.CallBack,
        SharedPreferences.OnSharedPreferenceChangeListener {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("title" to R.string.aloud_config)
        private val prefs get() = requireContext().defaultSharedPreferences
        private val switches = mutableSetOf<String>()
        private var ready = false

        private var engines = emptyList<HttpTTS>()
        private val speakEngineSummary: String
            get() = SpeechEngines.summary(ReadAloud.ttsEngine, engines, getString(R.string.system_tts))

        override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            viewLifecycleOwner.lifecycleScope.launch {
                SpeechEngines.rows().collect {
                    engines = it
                    upSpeakEngineSummary()
                }
            }
        }

        override fun onDestroyView() {
            ready = false
            super.onDestroyView()
        }

        override fun settings(): Map<String, Any> {
            val ns = "http://schemas.android.com/apk/res/android"
            val rows = mutableListOf<Map<String, Any>>()
            val defaults = prefs.edit()
            resources.getXml(R.xml.pref_config_aloud).use { xml ->
                while (xml.next() != XmlPullParser.END_DOCUMENT) {
                    if (xml.eventType != XmlPullParser.START_TAG) continue
                    val key = xml.getAttributeValue(ns, "key") ?: continue
                    val title = getString(xml.getAttributeResourceValue(ns, "title", 0))
                    val summary = if (key == PreferKey.ttsEngine) speakEngineSummary
                        else getString(xml.getAttributeResourceValue(ns, "summary", 0))
                    val row = mutableMapOf<String, Any>("key" to key, "title" to title, "summary" to summary)
                    if (xml.name.endsWith(".SwitchPreference")) {
                        switches.add(key)
                        val default = xml.getAttributeBooleanValue(ns, "defaultValue", false)
                        if (!prefs.contains(key)) defaults.putBoolean(key, default)
                        row["value"] = prefs.getBoolean(key, default)
                    }
                    rows.add(row)
                }
            }
            defaults.apply()
            ready = true
            val context = requireContext()
            fun switchColors(thumb: Boolean): Map<String, Int> {
                val colors = TintHelper.switchColors(context, context.accentColor, thumb, true, AppConfig.isNightTheme)
                val enabled = android.R.attr.state_enabled
                return mapOf(
                    "disabled" to colors.getColorForState(intArrayOf(-enabled), 0),
                    "off" to colors.getColorForState(intArrayOf(enabled), 0),
                    "on" to colors.getColorForState(intArrayOf(enabled, android.R.attr.state_checked), 0)
                )
            }
            return mapOf("items" to rows, "summary" to context.getCompatColor(R.color.tv_text_summary),
                "thumb" to switchColors(true), "track" to switchColors(false))
        }

        override fun onResume() {
            super.onResume()
            prefs.registerOnSharedPreferenceChangeListener(this)
            if (ready) channel.invokeMethod("changed", null)
        }

        override fun onPause() {
            prefs.unregisterOnSharedPreferenceChangeListener(this)
            super.onPause()
        }

        override fun onSharedPreferenceChanged(sharedPreferences: SharedPreferences?, key: String?) {
            if (!ready || key == null) return
            if ((key == PreferKey.readAloudByPage || key == PreferKey.streamReadAloudAudio) &&
                BaseReadAloudService.isRun) postEvent(EventBus.MEDIA_BUTTON, false)
            if (key == PreferKey.ttsEngine || key in switches) channel.invokeMethod("changed", null)
        }

        override fun upSpeakEngineSummary() {
            if (ready) channel.invokeMethod("changed", null)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> (requireParentFragment() as ReadAloudConfigDialog).resize((call.arguments as Int).dpToPx())
                "appTtsEngine" -> showDialogFragment(SpeakEngineDialog())
                "sysTtsConfig" -> IntentHelp.openTTSSetting()
                "set" -> {
                    val key = requireNotNull(call.argument<String>("key"))
                    require(key in switches)
                    if (key == PreferKey.pauseReadAloudWhilePhoneCalls &&
                        !prefs.getBoolean(PreferKey.ignoreAudioFocus, false)) return null
                    prefs.edit().putBoolean(key, requireNotNull(call.argument<Boolean>("value"))).apply()
                }
                else -> error("Unknown read aloud action")
            }
            return null
        }
    }
}
