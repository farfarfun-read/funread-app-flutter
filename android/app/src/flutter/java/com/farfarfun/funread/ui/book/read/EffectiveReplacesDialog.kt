package com.farfarfun.funread.ui.book.read

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall
import kotlin.math.roundToInt

class EffectiveReplacesDialog : EffectiveReplacesHost(R.layout.dialog_flutter_content) {
    private var rules = emptyList<ReplaceRule>()

    override fun onStart() {
        super.onStart()
        val metrics = resources.displayMetrics
        val row = 12 + 20 * resources.configuration.fontScale
        val decor = dialog?.window?.decorView ?: return
        // The original dialog reserves 24dp below the list even with its buttons hidden.
        val height = ((56 + 24 + row * rules.size) * metrics.density).roundToInt() +
            decor.paddingTop + decor.paddingBottom
        setLayout(0.9f, height.coerceAtMost(metrics.heightPixels))
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        rules = activeRules()
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Rules()).commitNow()
        }
    }

    class Rules : ReaderPane("effectiveRules") {
        private val dialog get() = requireParentFragment() as EffectiveReplacesDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("title" to R.string.effective_replaces)
        override fun settings() = mapOf("rules" to dialog.rules.map { it.name })
        override suspend fun handle(call: MethodCall) {
            require(call.method == "open")
            dialog.rules.getOrNull(call.arguments as Int)?.let { dialog.open(it) }
        }
    }
}
