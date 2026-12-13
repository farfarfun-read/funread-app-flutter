package com.farfarfun.funread.ui.welcome

import android.content.Intent
import android.graphics.drawable.BitmapDrawable
import android.os.Bundle
import androidx.core.view.postDelayed
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.constant.Theme
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.databinding.ActivityWelcomeBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.main.MainActivity
import com.farfarfun.funread.utils.BitmapUtils
import com.farfarfun.funread.utils.applyNavigationBarMargin
import com.farfarfun.funread.utils.fullScreen
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.setStatusBarColorAuto
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import com.farfarfun.funread.utils.windowSize
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

open class WelcomeActivity : BaseActivity<ActivityWelcomeBinding>() {

    override val binding by viewBinding(ActivityWelcomeBinding::inflate)

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        binding.vwTitleLine.setBackgroundColor(accentColor)
        binding.tvSlogan.applyNavigationBarMargin(withInitialMargin = true)
        // 避免从桌面启动程序后，会重新实例化入口类的activity
        if (intent.flags and Intent.FLAG_ACTIVITY_BROUGHT_TO_FRONT != 0) {
            finish()
        } else {
            binding.root.postDelayed(600) { startMainActivity() }
        }
    }

    override fun setupSystemBar() {
        fullScreen()
        setStatusBarColorAuto(backgroundColor, true, fullScreen)
        upNavigationBarColor()
    }

    override fun upBackgroundImage() {
        if (getPrefBoolean(PreferKey.customWelcome)) {
            kotlin.runCatching {
                when (ThemeConfig.getTheme()) {
                    Theme.Dark -> getPrefString(PreferKey.welcomeImageDark)?.let { path ->
                        val size = windowManager.windowSize
                        BitmapUtils.decodeBitmap(path, size.widthPixels, size.heightPixels).let {
                            binding.tvFunread.visible(AppConfig.welcomeShowTextDark)
                            binding.ivBook.visible(AppConfig.welcomeShowIconDark)
                            binding.tvSlogan.visible(AppConfig.welcomeShowTextDark)
                            window.decorView.background = BitmapDrawable(resources, it)
                            return
                        }
                    }

                    else -> getPrefString(PreferKey.welcomeImage)?.let { path ->
                        val size = windowManager.windowSize
                        BitmapUtils.decodeBitmap(path, size.widthPixels, size.heightPixels).let {
                            binding.tvFunread.visible(AppConfig.welcomeShowText)
                            binding.ivBook.visible(AppConfig.welcomeShowIcon)
                            binding.tvSlogan.visible(AppConfig.welcomeShowText)
                            window.decorView.background = BitmapDrawable(resources, it)
                            return
                        }
                    }
                }
            }
        }
        super.upBackgroundImage()
    }

    private fun startMainActivity() {
        lifecycleScope.launch {
            val openLastRead = if (getPrefBoolean(PreferKey.defaultToRead)) {
                withContext(Dispatchers.IO) {
                    appDb.bookDao.lastReadBook != null
                }
            } else {
                false
            }
            startActivity<MainActivity>()
            if (openLastRead) {
                startActivity<ReadBookActivity>()
            }
            finish()
        }
    }

}

class Launcher1 : WelcomeActivity()