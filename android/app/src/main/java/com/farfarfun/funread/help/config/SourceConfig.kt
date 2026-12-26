package com.farfarfun.funread.help.config

import com.farfarfun.funread.appCtx
import android.content.Context.MODE_PRIVATE
import androidx.core.content.edit
import com.farfarfun.funread.model.sourceScore

object SourceConfig {
    private val sp = appCtx.getSharedPreferences("SourceConfig", MODE_PRIVATE)
    @Synchronized
    fun setBookScore(origin: String, name: String, author: String, score: Int) {
        sp.edit {
            val preScore = getBookScore(origin, name, author)
            val total = getSourceScore(origin)
            putInt(origin, sourceScore(total, preScore, score))

            putInt("${origin}_${name}_${author}", score)
        }
    }

    fun getBookScore(origin: String, name: String, author: String): Int {
        return sp.getInt("${origin}_${name}_${author}", 0)
    }

    fun getSourceScore(origin: String): Int {
        return sp.getInt(origin, 0)
    }


    @Synchronized
    fun removeSource(origin: String) {
        sp.all.keys.filter {
            it == origin || it.startsWith("${origin}_")
        }.let {
            sp.edit {
                it.forEach {
                    remove(it)
                }
            }
        }
    }


}
