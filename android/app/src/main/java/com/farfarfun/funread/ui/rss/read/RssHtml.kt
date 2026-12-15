package com.farfarfun.funread.ui.rss.read

import com.farfarfun.funread.model.NativeCore

internal object RssHtml {
    fun render(content: String, style: String?): String {
        if (NativeCore.available) {
            NativeCore.rssHtml(content.toCharArray(), style.orEmpty().toCharArray())?.let {
                return it.concatToString()
            }
        }
        return legacy(content, style)
    }

    fun legacy(content: String, style: String?): String {
        return when {
            !style.isNullOrEmpty() -> {
                """
                    <style>
                        ${style}
                    </style>
                    $content
                """.trimIndent()
            }

            content.contains("<style>".toRegex()) -> {
                content
            }

            else -> {
                """
                    <style>
                        img{max-width:100% !important; width:auto; height:auto;}
                        video{object-fit:fill; max-width:100% !important; width:auto; height:auto;}
                        body{word-wrap:break-word; height:auto;max-width: 100%; width:auto;}
                    </style>
                    $content
                """.trimIndent()
            }
        }
    }
}
