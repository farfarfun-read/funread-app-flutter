package com.farfarfun.funread.base

import android.content.Context
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.help.DirectLinkUpload
import com.farfarfun.funread.ui.association.historyAction
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.splitNotBlank

internal class TextPrompt(
    val title: Int,
    val hint: String,
    val initial: String = "",
    val message: String? = null,
    val options: List<String> = emptyList(),
    val delete: ((String) -> Unit)? = null,
    val customGroup: Boolean = false,
    val cancel: Int? = android.R.string.cancel,
    val extra: Pair<Int, () -> Unit>? = null,
    val onCancel: () -> Unit = {},
    val onDismiss: () -> Unit = {},
    val submit: (String, Boolean) -> Unit
) {
    fun show(owner: FragmentActivity) = showTextPrompt(owner, owner.supportFragmentManager, this)
    fun show(owner: Fragment) = showTextPrompt(owner.requireContext(), owner.childFragmentManager, this)
}

internal fun exportPath(context: Context, path: String) = TextPrompt(
    R.string.export_success, context.getString(R.string.path), path,
    message = if (path.isAbsUrl()) DirectLinkUpload.getSummary() else null, cancel = null
) { _, _ -> context.sendToClip(path) }

internal fun onlineImport(key: String, open: (String) -> Unit): TextPrompt {
    val cache = ACache.get(cacheDir = false)
    val urls = cache.getAsString(key)?.splitNotBlank(",")?.toMutableList() ?: mutableListOf()
    if (key == "tocRuleUrl") {
        val default = "https://gitee.com/fisher52/YueDuJson/raw/master/myTxtChapterRule.json"
        if (default !in urls) urls.add(0, default)
    }
    fun update(value: String, remove: Boolean) {
        when (historyAction(value, value in urls, remove)) {
            -1 -> urls.remove(value)
            1 -> urls.add(0, value)
            else -> return
        }
        cache.put(key, urls.joinToString(","))
    }
    return TextPrompt(
        R.string.import_on_line, "url", options = urls.toList(), delete = { update(it, true) },
        cancel = if (key == "ttsUrlKey") null else android.R.string.cancel
    ) { value, _ ->
        update(value, false)
        open(value)
    }
}
