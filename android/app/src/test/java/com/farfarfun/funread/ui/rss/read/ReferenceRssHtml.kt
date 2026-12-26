package com.farfarfun.funread.ui.rss.read

internal object ReferenceRssHtml {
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
