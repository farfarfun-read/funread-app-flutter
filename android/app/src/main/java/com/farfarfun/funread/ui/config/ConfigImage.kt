package com.farfarfun.funread.ui.config

import android.net.Uri
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.importImage
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

internal fun Fragment.setConfigImage(key: String, uri: Uri, success: () -> Unit = {}) {
    fun save() {
        if (view == null) return
        viewLifecycleOwner.lifecycleScope.launch {
            val folder = if (key == PreferKey.bgImage || key == PreferKey.bgImageN) key else "covers"
            try {
                val file = importImage(uri, folder)
                putPrefString(key, file.absolutePath)
                if (key == PreferKey.defaultCover || key == PreferKey.defaultCoverDark) BookCover.upDefaultCover()
                success()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                toastOnUi(e.localizedMessage ?: e.toString())
            }
        }
    }
    if (uri.isContentScheme()) save()
    else PermissionsCompat.Builder().addPermissions(*Permissions.Group.STORAGE)
        .rationale(R.string.get_storage_per).onGranted { save() }.request()
}
