package com.farfarfun.funread.ui.association

import androidx.appcompat.app.AppCompatActivity
import com.farfarfun.funread.utils.showDialogFragment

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
        else -> return finish()
    }
    if (supportFragmentManager.findFragmentByTag(dialog::class.simpleName) == null) showDialogFragment(dialog)
}
