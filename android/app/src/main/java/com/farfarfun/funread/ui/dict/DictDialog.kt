package com.farfarfun.funread.ui.dict

import android.os.Bundle
import android.text.Html
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.URLSpan
import android.view.View
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.api.enabledDictionaries
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class DictDialog() : ReaderListDialog(fullWidth = true, height = 124) {
    constructor(word: String) : this() {
        arguments = Bundle().apply { putString("word", word) }
    }

    override fun panel() = DictPanel()

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (arguments?.getString("word").isNullOrEmpty()) {
            toastOnUi(R.string.cannot_empty)
            dismiss()
            return
        }
        super.onFragmentCreated(view, savedInstanceState)
    }
}

class DictPanel : ReaderPane("dict") {
    private val model by viewModels<DictViewModel>()
    private var rules = emptyList<DictRule>()
    private var request = 0
    private val links = mutableListOf<URLSpan>()

    override fun shouldAttachEngineToActivity() = false
    override val labels = emptyMap<String, Int>()

    override suspend fun handle(call: MethodCall): Any? {
        val host = requireParentFragment() as DictDialog
        when (call.method) {
            "rules" -> {
                rules = withContext(IO) { enabledDictionaries() }
                return rules.map { it.name }
            }
            "search" -> {
                val rule = rules[requireNotNull(call.argument<Int>("index"))]
                val current = requireNotNull(call.argument<Int>("request"))
                val word = requireNotNull(host.requireArguments().getString("word"))
                request = current
                links.clear()
                model.dict(rule, word) { html ->
                    if (isAdded && view != null && current == request) {
                        channel.invokeMethod("result", mapOf("request" to current, "parts" to spans(html)))
                    }
                }
            }
            "height" -> host.resize(call.arguments as Int)
            "link" -> if (call.argument<Int>("request") == request) {
                links.getOrNull(requireNotNull(call.argument<Int>("index")))?.onClick(requireView())
            }
            else -> error("Unknown dictionary action")
        }
        return null
    }

    private fun spans(html: String): List<Map<String, Any?>> {
        val text = Html.fromHtml(html, Html.FROM_HTML_MODE_COMPACT)
        val raw = text.toString()
        val secondary = requireContext().getColor(R.color.secondaryText)
        val accent = requireContext().accentColor
        links.clear()
        val parts = mutableListOf<Map<String, Any?>>()
        var start = 0
        while (start < text.length) {
            val end = text.nextSpanTransition(start, text.length, CharacterStyle::class.java)
            val styles = text.getSpans(start, end, CharacterStyle::class.java)
            val paint = TextPaint().apply {
                textSize = 14f
                color = secondary
                linkColor = accent
            }
            styles.forEach { it.updateDrawState(paint) }
            val link = styles.filterIsInstance<URLSpan>().firstOrNull()
            parts.add(mapOf(
                "text" to raw.substring(start, end),
                "color" to paint.color, "background" to paint.bgColor,
                "size" to paint.textSize.toDouble(),
                "bold" to (paint.isFakeBoldText || paint.typeface?.isBold == true),
                "italic" to (paint.textSkewX != 0f || paint.typeface?.isItalic == true),
                "underline" to paint.isUnderlineText, "strike" to paint.isStrikeThruText,
                "link" to link?.let { links.add(it); links.lastIndex }
            ))
            start = end
        }
        return parts
    }
}
