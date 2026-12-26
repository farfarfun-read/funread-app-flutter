package com.farfarfun.funread.help

import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.data.entities.KeyboardAssist
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import splitties.init.appCtx

object DefaultData {

    private fun asset(name: String) = appCtx.assets.open("defaultData/$name").bufferedReader().use { it.readText() }

    private inline fun <reified T> rules(name: String) = GSON.fromJsonArray<T>(asset(name)).getOrThrow()

    val httpTTS by lazy { HttpTTS.fromJsonArray(asset("httpTTS.json")).getOrThrow() }
    val readConfigs by lazy { rules<ReadBookConfig.Config>(ReadBookConfig.configFileName) }
    val txtTocRules by lazy { rules<TxtTocRule>("txtTocRule.json") }
    val themeConfigs by lazy { rules<ThemeConfig.Config>(ThemeConfig.configFileName) }
    val rssSources by lazy { rules<RssSource>("rssSources.json") }
    val coverRule by lazy { GSON.fromJsonObject<BookCover.CoverRule>(asset("coverRule.json")).getOrThrow() }
    val dictRules by lazy { rules<DictRule>("dictRules.json") }
    val keyboardAssists by lazy { rules<KeyboardAssist>("keyboardAssists.json") }
}
