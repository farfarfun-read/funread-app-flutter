package com.farfarfun.funread.ui.book.bookmark

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.utils.setLayout
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class BookmarkDialog() : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    constructor(bookmark: Bookmark, editPos: Int = -1) : this() {
        arguments = Bundle().apply {
            putInt("editPos", editPos)
            putParcelable("bookmark", bookmark)
        }
    }

    @Suppress("DEPRECATION")
    private val bookmark get() = arguments?.getParcelable<Bookmark>("bookmark")
    private val canDelete get() = (arguments?.getInt("editPos", -1) ?: -1) >= 0

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (bookmark == null) {
            dismiss()
        } else if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    class Editor : ReaderPane("bookmarkEditor") {
        init {
            requireArguments().putBoolean(ARG_SHOULD_DELAY_FIRST_ANDROID_VIEW_DRAW, true)
        }

        override fun getRenderMode() = RenderMode.surface
        private val host get() = requireParentFragment() as BookmarkDialog
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "bookmark" to R.string.bookmark, "content" to R.string.content, "note" to R.string.note_content
        )

        override fun settings() = checkNotNull(host.bookmark).let {
            mapOf("time" to it.time, "chapterName" to it.chapterName, "bookText" to it.bookText,
                "content" to it.content, "canDelete" to host.canDelete)
        }

        override suspend fun handle(call: MethodCall): Any? {
            val dialog = host
            val original = checkNotNull(dialog.bookmark)
            when (call.method) {
                "save" -> {
                    val mark = original.copy(
                        bookText = requireNotNull(call.argument<String>("bookText")),
                        content = requireNotNull(call.argument<String>("content"))
                    )
                    withContext(IO) { appDb.bookmarkDao.insert(mark) }
                }
                "delete" -> {
                    check(dialog.canDelete)
                    withContext(IO) { appDb.bookmarkDao.delete(original) }
                }
                "cancel" -> Unit
                else -> error("Unknown bookmark action")
            }
            dialog.dismiss()
            return null
        }
    }
}
