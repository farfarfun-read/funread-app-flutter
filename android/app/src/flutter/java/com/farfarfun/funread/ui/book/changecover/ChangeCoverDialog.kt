package com.farfarfun.funread.ui.book.changecover

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.coverSettings
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.resultCover
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall

class ChangeCoverDialog() : BaseDialogFragment(R.layout.dialog_flutter_content) {
    constructor(name: String, author: String) : this() {
        arguments = Bundle().apply {
            putString("name", name)
            putString("author", author)
        }
    }

    private val model by viewModels<ChangeCoverViewModel>()

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        model.initData(arguments)
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Covers()).commitNow()
        }
    }

    class Covers : ReaderPane("changeCover") {
        private val dialog get() = requireParentFragment() as ChangeCoverDialog
        private val model get() = dialog.model
        private val books get() = model.items.value.orEmpty()

        override val labels = mapOf(
            "cover" to R.string.img_cover, "title" to R.string.change_cover_source,
            "stop" to R.string.stop, "refresh" to R.string.refresh
        )

        override fun settings() = mapOf(
            "stop" to requireContext().drawableBytes(R.drawable.ic_stop_black_24dp),
            "refresh" to requireContext().drawableBytes(R.drawable.ic_refresh_black_24dp)
        )

        override fun shouldAttachEngineToActivity() = true

        private fun snapshot() = mapOf(
            "loading" to (model.searchStateData.value == true),
            "rows" to books.map {
                mapOf("url" to it.bookUrl, "name" to it.name, "author" to it.author,
                    "cover" to it.coverUrl, "origin" to it.origin, "source" to it.originName)
            }
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "artwork" -> return requireContext().coverSettings(128)
                "preview" -> return requireContext().resultCover(call, books, 128, wifiOnly = false)
                "ready" -> {
                    model.items.observe(viewLifecycleOwner) { channel.invokeMethod("update", snapshot()) }
                    model.searchStateData.observe(viewLifecycleOwner) { channel.invokeMethod("update", snapshot()) }
                    return snapshot()
                }
                "toggle" -> if (call.arguments == (model.searchStateData.value == true)) model.startOrStopSearch()
                "select" -> {
                    val url = call.argument<String>("url")
                    val cover = call.argument<String>("cover")
                    val origin = call.argument<String>("origin")
                    val item = books.firstOrNull { it.bookUrl == url && it.coverUrl == cover && it.origin == origin }
                        ?: return null
                    (activity as? CallBack)?.coverChangeTo(item.coverUrl.orEmpty())
                    dialog.dismissAllowingStateLoss()
                }
                else -> error("Unknown cover action")
            }
            return null
        }
    }

    interface CallBack {
        fun coverChangeTo(coverUrl: String)
    }
}
