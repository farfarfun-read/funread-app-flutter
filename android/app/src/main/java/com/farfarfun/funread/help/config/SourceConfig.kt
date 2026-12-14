package com.farfarfun.funread.help.config

import android.content.Context.MODE_PRIVATE
import androidx.core.content.edit
import com.farfarfun.funread.model.NativeCore
import splitties.init.appCtx

object SourceConfig {
    private val sp = appCtx.getSharedPreferences("SourceConfig", MODE_PRIVATE)
    fun setBookScore(origin: String, name: String, author: String, score: Int) {
        sp.edit {
            val preScore = getBookScore(origin, name, author)
            val total = getSourceScore(origin)
            putInt(origin, if (NativeCore.available) NativeCore.sourceScore(total, preScore, score)
                else total + (score - preScore))

            putInt("${origin}_${name}_${author}", score)
        }
    }

    fun getBookScore(origin: String, name: String, author: String): Int {
        return sp.getInt("${origin}_${name}_${author}", 0)
    }

    fun getSourceScore(origin: String): Int {
        return sp.getInt(origin, 0)
    }


    fun removeSource(origin: String) {
        sp.all.keys.filter {
            it.startsWith(origin)
        }.let {
            sp.edit {
                it.forEach {
                    remove(it)
                }
            }
        }
    }


}
