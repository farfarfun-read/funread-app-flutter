package com.farfarfun.funread.ui.book.group

import android.os.Bundle
import android.graphics.Bitmap
import androidx.core.graphics.drawable.toBitmap
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.setLayout
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import java.io.ByteArrayOutputStream
import java.util.concurrent.ExecutionException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class GroupEditDialog() : GroupEditHost(R.layout.dialog_flutter_content, true) {
    constructor(bookGroup: BookGroup?) : this() { editGroup(bookGroup) }
    private val editor get() = childFragmentManager.findFragmentById(R.id.dialog_flutter_content) as? Editor

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (editor == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    override fun showCover(path: String) {
        editor?.updateCover()
    }

    class Editor : ReaderPane("groupEdit") {
        private val host get() = requireParentFragment() as GroupEditDialog
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
        override val labels get() = mapOf(
            "title" to if (host.group == null) R.string.add_group else R.string.group_edit,
            "name" to R.string.group_name, "cover" to R.string.img_cover, "sort" to R.string.sort,
            "refresh" to R.string.allow_drop_down_refresh
        )

        override fun settings() = mapOf(
            "card" to requireContext().getColor(R.color.background_menu),
            "name" to host.group?.groupName.orEmpty(),
            "sorts" to host.sorts, "sort" to host.sort, "canDelete" to host.canDelete,
            "refresh" to (host.group?.enableRefresh ?: true)
        )

        private suspend fun preview(): ByteArray {
            val path = host.cover
            if (!AppConfig.useDefaultCover && !path.isNullOrEmpty()) {
                try {
                    return requireContext().readerImage("", path, 90, 126)
                } catch (_: ExecutionException) {
                    // Invalid saved paths show the configured default cover.
                }
            }
            return withContext(IO) {
                val output = ByteArrayOutputStream()
                BookCover.defaultDrawable.toBitmap().compress(Bitmap.CompressFormat.PNG, 100, output)
                output.toByteArray()
            }
        }

        fun updateCover() = channel.invokeMethod("cover", null)

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "preview" -> return preview()
                "cover" -> host.chooseCover()
                "cancel" -> host.dismiss()
                "delete" -> host.deleteGroup()
                "save" -> return host.save(requireNotNull(call.argument<String>("name")),
                    requireNotNull(call.argument<Int>("sort")), requireNotNull(call.argument<Boolean>("refresh")))
            }
            return null
        }
    }
}
