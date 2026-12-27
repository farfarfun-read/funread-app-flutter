package com.farfarfun.funread.base

import android.content.Context
import android.content.res.Configuration
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.os.Bundle
import android.view.MotionEvent
import androidx.activity.addCallback
import androidx.annotation.RequiresApi
import androidx.fragment.app.FragmentActivity
import android.view.View
import androidx.annotation.IdRes
import androidx.annotation.LayoutRes
import androidx.fragment.app.FragmentContainerView
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.utils.isNightMode
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.applyBackgroundTint
import com.farfarfun.funread.utils.disableAutoFill
import com.farfarfun.funread.utils.fullScreen
import com.farfarfun.funread.utils.hideSoftInput
import com.farfarfun.funread.utils.setLightStatusBar
import com.farfarfun.funread.utils.setNavigationBarColorAuto
import com.farfarfun.funread.utils.setStatusBarColorAuto
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.windowSize


abstract class BaseActivity(
    @IdRes private val paneId: Int = 0,
    @LayoutRes private val layoutId: Int = 0,
    private val lightStatusIcons: Boolean = false,
    private val imageBg: Boolean = true
) : FragmentActivity() {

    protected val screenRoot: View by lazy(LazyThreadSafetyMode.NONE) {
        if (layoutId != 0) layoutInflater.inflate(layoutId, null) else {
            require(paneId != 0)
            FragmentContainerView(this).apply { id = paneId }
        }
    }

    protected fun <T : View> screenView(@IdRes id: Int) = lazy(LazyThreadSafetyMode.NONE) {
        checkNotNull(screenRoot.findViewById<T>(id))
    }

    val isInMultiWindow get() = isInMultiWindowMode

    override fun attachBaseContext(newBase: Context) {
        super.attachBaseContext(AppContextWrapper.wrap(newBase, AppConfig.isNightTheme))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        window.decorView.disableAutoFill()
        window.decorView.applyBackgroundTint(backgroundColor)
        super.onCreate(savedInstanceState)
        setupSystemBar()
        setContentView(screenRoot)
        upBackgroundImage()
        onBackPressedDispatcher.addCallback(this) {
            finish()
        }
        observeReaderTheme(recreateOnSettingsChange)
        observeLiveBus()
        onActivityCreated(savedInstanceState)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    override fun onMultiWindowModeChanged(isInMultiWindowMode: Boolean, newConfig: Configuration) {
        super.onMultiWindowModeChanged(isInMultiWindowMode, newConfig)
        setupSystemBar()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        setupSystemBar()
    }

    abstract fun onActivityCreated(savedInstanceState: Bundle?)

    protected open val recreateOnSettingsChange = false

    open fun upBackgroundImage() {
        if (imageBg) {
            try {
                ThemeConfig.getBgImage(this, windowManager.windowSize)?.let {
                    window.decorView.background = BitmapDrawable(resources, it)
                }
            } catch (e: OutOfMemoryError) {
                toastOnUi("背景图片太大,内存溢出")
            } catch (e: Exception) {
                AppLog.put("加载背景出错\n${e.localizedMessage}", e)
            }
        }
    }

    open fun setupSystemBar() {
        if (!isInMultiWindow) {
            fullScreen()
        }
        val isTransparentStatusBar = AppConfig.isTransparentStatusBar
        val statusBarColor = ThemeStore.statusBarColor(this, isTransparentStatusBar)
        setStatusBarColorAuto(statusBarColor, isTransparentStatusBar)
        if (lightStatusIcons) setLightStatusBar(false)
        upNavigationBarColor()
    }

    open fun upNavigationBarColor() {
        if (AppConfig.immNavigationBar) {
            setNavigationBarColorAuto(ThemeStore.navigationBarColor(this))
        } else {
            val nbColor = ColorUtils.darkenColor(ThemeStore.navigationBarColor(this))
            setNavigationBarColorAuto(nbColor)
        }
    }

    open fun observeLiveBus() {
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        return try {
            super.dispatchTouchEvent(ev)
        } catch (e: IllegalArgumentException) {
            e.printStackTrace()
            false
        }
    }

    override fun finish() {
        currentFocus?.hideSoftInput()
        super.finish()
    }
}

internal fun FragmentActivity.observeReaderTheme(always: Boolean = false) {
    observeEvent<String>(EventBus.RECREATE) {
        if (!isFinishing && (always || resources.configuration.isNightMode != AppConfig.isNightTheme)) {
            recreate()
        }
    }
}
