package com.farfarfun.funread.ui.rss.favorites

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.utils.setLayout
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

class RssFavoritesDialog() : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    constructor(article: RssArticle) : this() {
        arguments = bundleOf("title" to article.title, "group" to article.group)
    }

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (arguments == null) {
            dismiss()
        } else if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    class Editor : ReaderPane("favoriteEditor") {
        private val host get() = requireParentFragment() as RssFavoritesDialog
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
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
