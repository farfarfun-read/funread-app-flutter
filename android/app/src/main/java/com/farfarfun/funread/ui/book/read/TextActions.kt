package com.farfarfun.funread.ui.book.read

import android.app.SearchManager
import android.content.Context
import android.content.Intent
import android.content.pm.ResolveInfo
import android.net.Uri
import android.os.Build
import androidx.annotation.RequiresApi
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.share
import com.farfarfun.funread.utils.toastOnUi

enum class SelectionAction(val label: Int) {
    REPLACE(R.string.replace), COPY(android.R.string.copy), BOOKMARK(R.string.bookmark),
    ALOUD(R.string.read_aloud), DICT(R.string.dict), SEARCH(R.string.search_content),
    BROWSER(R.string.browser), SHARE(R.string.share)
}

data class TextAction(val title: String, val action: SelectionAction? = null, val intent: Intent? = null)

interface TextActionCallback {
    val selectedText: String
    fun onMenuItemSelected(action: SelectionAction): Boolean
    fun onMenuActionFinally()
}

internal class TextActions(private val context: Context, private val callBack: TextActionCallback) {
    val menuItems: List<TextAction> = buildList {
        for (action in SelectionAction.entries) add(TextAction(context.getString(action.label), action))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                for (info in getSupportedActivities()) {
                    val title = info.loadLabel(context.packageManager).toString()
                    add(TextAction(title, intent = createProcessTextIntentForResolveInfo(info)))
                }
            } catch (error: Exception) {
                context.toastOnUi("获取文字操作菜单出错:${error.localizedMessage}")
            }
        }
    }

    fun run(item: TextAction) {
        try {
            if (item.action == null || !callBack.onMenuItemSelected(item.action)) onMenuItemSelected(item)
        } finally {
            callBack.onMenuActionFinally()
        }
    }

    fun toggleSpeech() {
        if (AppConfig.contentSelectSpeakMod == 0) {
            AppConfig.contentSelectSpeakMod = 1
            context.toastOnUi("切换为从选择的地方开始一直朗读")
        } else {
            AppConfig.contentSelectSpeakMod = 0
            context.toastOnUi("切换为朗读选择内容")
        }
    }

    private fun onMenuItemSelected(item: TextAction) {
        when (item.action) {
            SelectionAction.COPY -> context.sendToClip(callBack.selectedText)
            SelectionAction.SHARE -> context.share(callBack.selectedText)
            SelectionAction.BROWSER -> {
                kotlin.runCatching {
                    val intent = if (callBack.selectedText.isAbsUrl()) {
                        Intent(Intent.ACTION_VIEW).apply {
                            data = Uri.parse(callBack.selectedText)
                        }
                    } else {
                        Intent(Intent.ACTION_WEB_SEARCH).apply {
                            putExtra(SearchManager.QUERY, callBack.selectedText)
                        }
                    }
                    context.startActivity(intent)
                }.onFailure {
                    it.printOnDebug()
                    context.toastOnUi(it.localizedMessage ?: "ERROR")
                }
            }

            else -> item.intent?.let {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    kotlin.runCatching {
                        it.putExtra(Intent.EXTRA_PROCESS_TEXT, callBack.selectedText)
                        context.startActivity(it)
                    }.onFailure { e ->
                        AppLog.put("执行文本菜单操作出错\n$e", e, true)
                    }
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.M)
    private fun createProcessTextIntent(): Intent {
        return Intent()
            .setAction(Intent.ACTION_PROCESS_TEXT)
            .setType("text/plain")
    }

    @RequiresApi(Build.VERSION_CODES.M)
    private fun getSupportedActivities(): List<ResolveInfo> {
        return context.packageManager
            .queryIntentActivities(createProcessTextIntent(), 0)
    }

    @RequiresApi(Build.VERSION_CODES.M)
    private fun createProcessTextIntentForResolveInfo(info: ResolveInfo): Intent {
        return createProcessTextIntent()
            .putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, false)
            .setClassName(info.activityInfo.packageName, info.activityInfo.name)
    }
}
