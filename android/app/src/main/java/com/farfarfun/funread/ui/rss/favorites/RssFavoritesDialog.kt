package com.farfarfun.funread.ui.rss.favorites

import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.data.entities.RssArticle
import io.flutter.plugin.common.MethodCall

class RssFavoritesDialog() : ReaderFormDialog() {
    constructor(article: RssArticle) : this() {
        arguments = bundleOf("title" to article.title, "group" to article.group)
    }

    override fun panel() = FavoriteEditor()

    class FavoriteEditor : ReaderFormDialog.Editor("favoriteEditor") {
        private val host get() = requireParentFragment() as RssFavoritesDialog
        override val labels = mapOf(
            "favorite" to R.string.favorite, "title" to R.string.title, "groupName" to R.string.group_name
        )

        override fun settings() = mapOf(
            "card" to requireContext().getColor(R.color.background_card),
            "title" to host.requireArguments().getString("title").orEmpty(),
            "group" to host.requireArguments().getString("group").orEmpty()
        )

        override suspend fun handle(call: MethodCall) {
            val dialog = host
            val callback = (dialog.parentFragment as? Callback) ?: (dialog.activity as? Callback)
            when (call.method) {
                "save" -> callback?.updateFavorite(
                    requireNotNull(call.argument<String>("title")),
                    requireNotNull(call.argument<String>("group"))
                )
                "delete" -> callback?.deleteFavorite()
                "cancel" -> Unit
                else -> error("Unknown favorite action")
            }
            dialog.dismissAllowingStateLoss()
        }
    }

    interface Callback {
        fun updateFavorite(title: String?, group: String?)
        fun deleteFavorite()
    }
}
