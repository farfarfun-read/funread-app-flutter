package com.farfarfun.funread.ui.about

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.settingsLayout
import com.farfarfun.funread.constant.AppConst.appInfo
import com.farfarfun.funread.utils.MenuExtensions
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.share
import io.flutter.plugin.common.MethodCall

class AboutActivity : ReaderFlutterActivity("about") {
    private val actions by lazy { AboutActions(this) }
    private var checking = false

    override val labels = mapOf(
        "title" to R.string.about, "name" to R.string.app_name, "license" to R.string.about_license_pill,
        "description" to R.string.about_description, "share" to R.string.share, "scoring" to R.string.scoring,
        "check_update" to R.string.check_update, "checking" to R.string.about_checking_update,
        "update_log" to R.string.update_log
    )

    override fun settings() = mapOf(
        "menuColor" to MenuExtensions.getMenuColor(this),
        "summary" to getCompatColor(R.color.tv_text_summary),
        "version" to appInfo.versionName.trim(), "checking" to checking,
        "rows" to settingsLayout("about").map { it.row(this) }, "card" to getCompatColor(R.color.background_card),
        "pill" to getCompatColor(R.color.transparent10), "icon" to drawableBytes(R.mipmap.ic_launcher),
        "share" to drawableBytes(R.drawable.ic_share), "scoring" to drawableBytes(R.drawable.ic_scoring),
        "update" to drawableBytes(R.drawable.ic_update)
    )

    internal fun setCheckingUpdate(value: Boolean) {
        checking = value
        if (!isDestroyed) channel.invokeMethod("checking", value)
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "scoring" -> openUrl("market://details?id=$packageName")
            "share" -> share(getString(R.string.app_share_description), getString(R.string.app_name))
            else -> actions.perform(call.method)
        }
        return null
    }
}
