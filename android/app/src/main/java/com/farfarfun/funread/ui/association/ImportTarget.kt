package com.farfarfun.funread.ui.association

import androidx.appcompat.app.AppCompatActivity
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.splitNotBlank

internal fun importGroup(old: String?, group: String, append: Boolean): String {
    if (!append || old == null) return group
    if (NativeCore.available) {
        NativeCore.appendImportGroup(old.toCharArray(), group.toCharArray())?.let { return it }
    }
    return old.splitNotBlank(AppPattern.splitGroupRegex).toMutableSet()
        .apply { add(group) }.joinToString(",")
}

internal fun AppCompatActivity.showImport(kind: String, source: String) {
    val dialog = when (kind) {
        "bookSource" -> ImportBookSourceDialog(source, true)
        "rssSource" -> ImportRssSourceDialog(source, true)
        "replaceRule" -> ImportReplaceRuleDialog(source, true)
        "httpTts" -> ImportHttpTtsDialog(source, true)
        "theme" -> ImportThemeDialog(source, true)
        "txtRule" -> ImportTxtTocRuleDialog(source, true)
        "dictRule" -> ImportDictRuleDialog(source, true)
        "addToBookshelf" -> AddToBookshelfDialog(source, true)
        else -> return
    }
    showDialogFragment(dialog)
}

internal fun legacyImportRoute(path: String?, host: String?): String = when (path) {
    "/bookSource" -> "bookSource"
    "/rssSource" -> "rssSource"
    "/replaceRule" -> "replaceRule"
    "/textTocRule" -> "txtRule"
    "/httpTTS" -> "httpTts"
    "/dictRule" -> "dictRule"
    "/theme" -> "theme"
    "/readConfig" -> "readConfig"
    "/addToBookshelf" -> "addToBookshelf"
    "/importonline" -> when (host) {
        "booksource" -> "bookSource"
        "rsssource" -> "rssSource"
        "replace" -> "replaceRule"
        else -> "detect"
    }
    else -> "detect"
}

internal fun legacyImportKind(keys: Set<String>): String = when {
    "bookSourceUrl" in keys -> "bookSource"
    "sourceUrl" in keys -> "rssSource"
    "pattern" in keys -> "replaceRule"
    "themeName" in keys -> "theme"
    "showRule" in keys -> "dictRule"
    "name" in keys && "rule" in keys -> "txtRule"
    "name" in keys && "url" in keys -> "httpTts"
    else -> ""
}
