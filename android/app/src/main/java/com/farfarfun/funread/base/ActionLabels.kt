package com.farfarfun.funread.base

import android.content.Context
import androidx.annotation.StringRes

internal fun Context.actionRow(@StringRes id: Int, checked: Boolean? = null, title: String = getString(id)): Map<String, Any> =
    mapOf("id" to id, "title" to title, "checkable" to (checked != null), "checked" to (checked == true))

internal fun Context.actionLabels(@StringRes vararg ids: Int) = ids.associateWith { getString(it) }
