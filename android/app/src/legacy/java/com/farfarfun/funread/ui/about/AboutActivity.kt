package com.farfarfun.funread.ui.about

import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Outline
import android.os.Bundle
import android.text.Spannable
import android.text.SpannableString
import android.text.style.ForegroundColorSpan
import android.view.Menu
import android.view.MenuItem
import android.view.View
import android.view.ViewOutlineProvider
import androidx.core.widget.TextViewCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.constant.AppConst.appInfo
import com.farfarfun.funread.databinding.ActivityAboutBinding
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.share
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding


class AboutActivity : BaseActivity<ActivityAboutBinding>() {

    override val binding by viewBinding(ActivityAboutBinding::inflate)

    private val aboutFragment: AboutFragment?
        get() = supportFragmentManager.findFragmentByTag(FRAGMENT_TAG) as? AboutFragment

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        // Rounded clip for the launcher icon in the Hero card
        binding.ivAppIcon.clipToOutline = true
        binding.ivAppIcon.outlineProvider = object : ViewOutlineProvider() {
            override fun getOutline(view: View, outline: Outline) {
                outline.setRoundRect(0, 0, view.width, view.height, 16.dpToPx().toFloat())
            }
        }

        // Version pill & primary check-update CTA tinted with current theme accentColor
        val displayVersion = appInfo.versionName.trim().let {
            if (it.startsWith("v", ignoreCase = true)) it else "v$it"
        }
        binding.tvVersionPill.text = displayVersion
        val onAccent = if (androidx.core.graphics.ColorUtils.calculateLuminance(accentColor) > 0.22) {
            Color.BLACK
        } else {
            Color.WHITE
        }
        binding.tvVersionPill.backgroundTintList = ColorStateList.valueOf(accentColor)
        binding.tvVersionPill.setTextColor(onAccent)

        binding.btnCheckUpdate.backgroundTintList = ColorStateList.valueOf(accentColor)
        binding.btnCheckUpdate.setTextColor(onAccent)
        TextViewCompat.setCompoundDrawableTintList(
            binding.btnCheckUpdate,
            ColorStateList.valueOf(onAccent)
        )

        var fragment = supportFragmentManager.findFragmentByTag(FRAGMENT_TAG) as? AboutFragment
        if (fragment == null) {
            fragment = AboutFragment()
            supportFragmentManager.beginTransaction()
                .replace(R.id.fl_fragment, fragment, FRAGMENT_TAG)
                .commit()
        }

        binding.btnCheckUpdate.setOnClickListener {
            aboutFragment?.checkUpdate()
        }
        binding.btnUpdateLog.setOnClickListener {
            aboutFragment?.showUpdateLog()
        }

        binding.tvAppSummary.post {
            kotlin.runCatching {
                val span = ForegroundColorSpan(accentColor)
                val spannableString = SpannableString(binding.tvAppSummary.text)
                val brand = getString(R.string.app_name)
                val start = spannableString.indexOf(brand)
                if (start >= 0) {
                    spannableString.setSpan(
                        span, start, start + brand.length,
                        Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
                    )
                    binding.tvAppSummary.text = spannableString
                }
            }
        }
    }

    internal fun setCheckingUpdate(checking: Boolean) {
        binding.btnCheckUpdate.isEnabled = !checking
        binding.btnCheckUpdate.alpha = if (checking) 0.65f else 1f
        binding.btnCheckUpdate.setText(
            if (checking) R.string.about_checking_update else R.string.check_update
        )
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.about, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_scoring -> openUrl("market://details?id=$packageName")
            R.id.menu_share_it -> share(
                getString(R.string.app_share_description),
                getString(R.string.app_name)
            )
        }
        return super.onCompatOptionsItemSelected(item)
    }

    companion object {
        private const val FRAGMENT_TAG = "aboutFragment"
    }

}
