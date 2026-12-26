package com.farfarfun.funread.ui.welcome

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.ActivityWelcomeBinding
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

internal fun WelcomeActivity.showWelcome(binding: ActivityWelcomeBinding, text: Boolean, icon: Boolean) {
    if (supportFragmentManager.findFragmentById(binding.root.id) != null || (!text && !icon)) return
    val panel = WelcomeContent()
    panel.requireArguments().apply {
        putBoolean("text", text)
        putBoolean("icon", icon)
    }
    supportFragmentManager.beginTransaction().add(binding.root.id, panel).commitNow()
}

class WelcomeContent : ReaderPane("welcome") {
    override fun getTransparencyMode() = TransparencyMode.transparent
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf("title" to R.string.app_name, "welcome" to R.string.welcome)
    override fun settings() = buildMap<String, Any> {
        put("showText", requireArguments().getBoolean("text"))
        if (requireArguments().getBoolean("icon")) {
            put("icon", resources.openRawResource(R.drawable.image_funread).use { it.readBytes() })
        }
    }

    override suspend fun handle(call: MethodCall) = Unit
}
