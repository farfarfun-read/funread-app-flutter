package com.farfarfun.funread.ui.config

import com.farfarfun.funread.appCtx
import androidx.fragment.app.Fragment
import android.net.Uri
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.readUri
import com.farfarfun.funread.utils.toastOnUi
import java.io.FileOutputStream

internal fun Fragment.setConfigImage(preferenceKey: String, uri: Uri) {
    readUri(uri) { fileDoc, inputStream ->
        kotlin.runCatching {
            var file = requireContext().externalFiles
            val suffix = fileDoc.name.substringAfterLast(".")
            val fileName = uri.inputStream(requireContext()).getOrThrow().use {
                MD5Utils.md5Encode(it) + ".$suffix"
            }
            file = FileUtils.createFileIfNotExist(file, "covers", fileName)
            FileOutputStream(file).use {
                inputStream.copyTo(it)
            }
            putPrefString(preferenceKey, file.absolutePath)
            if (preferenceKey == PreferKey.defaultCover || preferenceKey == PreferKey.defaultCoverDark) {
                BookCover.upDefaultCover()
            }
        }.onFailure {
            appCtx.toastOnUi(it.localizedMessage)
        }
    }
}
