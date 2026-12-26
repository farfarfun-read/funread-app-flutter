package com.farfarfun.funread.ui.book.read

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.drawable.GradientDrawable
import android.util.AttributeSet
import android.view.LayoutInflater
import android.view.Menu
import androidx.core.view.iterator
import com.farfarfun.funread.ui.book.manga.ReadMangaActivity
import android.view.animation.Animation
import android.widget.FrameLayout
import androidx.core.view.isGone
import androidx.core.view.isVisible
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.ViewMangaMenuBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.source.getSourceType
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.browser.WebViewActivity
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.ConstraintModify
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.applyNavigationBarPadding
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.invisible
import com.farfarfun.funread.utils.loadAnimation
import com.farfarfun.funread.utils.modifyBegin
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.visible

class MangaMenu @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
) : FrameLayout(context, attrs) {
    private val binding = ViewMangaMenuBinding.inflate(LayoutInflater.from(context), this, true)
    private val controls = MangaControls(this, binding.readerMenuControls)
    internal var seekMax = 100
        private set
    internal var seekPosition = 0
        private set
    private val callBack: CallBack get() = activity as CallBack
    var canShowMenu: Boolean = false
    private val menuTopIn: Animation by lazy {
        loadAnimation(context, R.anim.anim_readbook_top_in)
    }
    private val menuTopOut: Animation by lazy {
        loadAnimation(context, R.anim.anim_readbook_top_out)
    }
    private val menuBottomIn: Animation by lazy {
        loadAnimation(context, R.anim.anim_readbook_bottom_in)
    }
    private val menuBottomOut: Animation by lazy {
        loadAnimation(context, R.anim.anim_readbook_bottom_out)
    }
    private var isMenuOutAnimating = false
    private var bgColor = context.bottomBackground

    private val menuOutListener = object : Animation.AnimationListener {
        override fun onAnimationStart(animation: Animation) {
            isMenuOutAnimating = true
            binding.vwMenuBg.setOnClickListener(null)
        }

        override fun onAnimationEnd(animation: Animation) {
            this@MangaMenu.invisible()
            binding.titleBar.invisible()
            binding.bottomMenu.invisible()
            isMenuOutAnimating = false
            canShowMenu = false
            callBack.upSystemUiVisibility(false)
        }

        override fun onAnimationRepeat(animation: Animation) = Unit
    }
    private val menuInListener = object : Animation.AnimationListener {
        override fun onAnimationStart(animation: Animation) {
            binding.tvSourceAction.text =
                ReadManga.bookSource?.bookSourceName ?: context.getString(R.string.book_source)
            callBack.upSystemUiVisibility(true)
            binding.tvSourceAction.isGone = false
        }

        @SuppressLint("RtlHardcoded")
        override fun onAnimationEnd(animation: Animation) {
            binding.run {
                vwMenuBg.setOnClickListener { runMenuOut() }
            }
        }

        override fun onAnimationRepeat(animation: Animation) = Unit
    }

    init {
        initView()
        bindEvent()
    }

    private fun initView() = binding.run {
        initAnimation()
        val brightnessBackground = GradientDrawable()
        brightnessBackground.cornerRadius = 5F.dpToPx()
        brightnessBackground.setColor(ColorUtils.adjustAlpha(bgColor, 0.5f))
        if (AppConfig.isEInkMode) {
            titleBar.setBackgroundResource(R.drawable.bg_eink_border_bottom)
            bottomMenu.setBackgroundResource(R.drawable.bg_eink_border_top)
        } else {
            bottomMenu.setBackgroundColor(bgColor)
        }
        if (AppConfig.showReadTitleBarAddition) {
            titleBarAddition.visible()
        } else {
            titleBarAddition.gone()
        }
        upBrightnessVwPos()
        /**
         * 确保视图不被导航栏遮挡
         */
        bottomMenu.applyNavigationBarPadding()
    }

    private fun upBrightnessVwPos() {
        if (AppConfig.brightnessVwPos) {
            binding.root.modifyBegin()
                .clear(R.id.ll_brightness, ConstraintModify.Anchor.LEFT)
                .rightToRightOf(R.id.ll_brightness, R.id.vw_menu_root)
                .commit()
        } else {
            binding.root.modifyBegin()
                .clear(R.id.ll_brightness, ConstraintModify.Anchor.RIGHT)
                .leftToLeftOf(R.id.ll_brightness, R.id.vw_menu_root)
                .commit()
        }
    }

    private fun initAnimation() {
        menuTopIn.setAnimationListener(menuInListener)
        menuTopOut.setAnimationListener(menuOutListener)
    }

    fun runMenuOut(anim: Boolean = !AppConfig.isEInkMode) {
        if (isMenuOutAnimating) {
            return
        }
        if (this.isVisible) {
            if (anim) {
                binding.titleBar.startAnimation(menuTopOut)
                binding.bottomMenu.startAnimation(menuBottomOut)
            } else {
                menuOutListener.onAnimationStart(menuBottomOut)
                menuOutListener.onAnimationEnd(menuBottomOut)
            }
        }
    }

    fun runMenuIn(anim: Boolean = !AppConfig.isEInkMode) {
        controls.show()
        this.visible()
        binding.titleBar.visible()
        binding.bottomMenu.visible()
        if (anim) {
            binding.titleBar.startAnimation(menuTopIn)
            binding.bottomMenu.startAnimation(menuBottomIn)
        } else {
            menuInListener.onAnimationStart(menuBottomIn)
            menuInListener.onAnimationEnd(menuBottomIn)
        }
    }


    private fun bindEvent() = binding.run {
        vwMenuBg.setOnClickListener { runMenuOut() }
        titleBar.toolbar.setOnClickListener {
            callBack.openBookInfoActivity()
        }
        val chapterViewClickListener = OnClickListener {
            if (AppConfig.readUrlInBrowser) {
                context.openUrl(tvChapterUrl.text.toString().substringBefore(",{"))
            } else {
                context.startActivity<WebViewActivity> {
                    val url = tvChapterUrl.text.toString()
                    val bookSource = ReadBook.bookSource
                    putExtra("title", tvChapterName.text)
                    putExtra("url", url)
                    putExtra("sourceOrigin", bookSource?.bookSourceUrl)
                    putExtra("sourceName", bookSource?.bookSourceName)
                    putExtra("sourceType", bookSource?.getSourceType())
                }
            }
        }
        val chapterViewLongClickListener = OnLongClickListener {
            confirmBrowser()
            true
        }
        tvChapterName.setOnClickListener(chapterViewClickListener)
        tvChapterName.setOnLongClickListener(chapterViewLongClickListener)
        tvChapterUrl.setOnClickListener(chapterViewClickListener)
        tvChapterUrl.setOnLongClickListener(chapterViewLongClickListener)
    }

    internal fun onReadAction(action: String, index: Int? = null) {
        when (action) {
            "previous" -> ReadManga.moveToPrevChapter(true)
            "next" -> ReadManga.moveToNextChapter(true)
            "seekStart" -> binding.vwMenuBg.setOnClickListener(null)
            "seekTo" -> if (index != null && index in 0..seekMax) {
                seekPosition = index
                callBack.skipToPage(index)
            }
            "seek" -> binding.vwMenuBg.setOnClickListener { runMenuOut() }
        }
    }

    private var toolbar: Menu? = null

    internal fun prepareToolbar(menu: Menu) {
        (activity as ReadMangaActivity).menuInflater.inflate(R.menu.book_manga, menu)
        toolbar = menu
        refresh()
    }

    fun refresh() {
        toolbar?.let { menu ->
            val host = activity as ReadMangaActivity
            for (item in menu) {
                item.isVisible = host.controls.visible(item.itemId)
                host.mangaTitle(item.itemId)?.let { item.title = it }
                host.controls.checked(item.itemId)?.let { item.isChecked = it }
            }
        }
        controls.update()
    }

    fun upSeekBar(value: Int, count: Int) {
        seekMax = (count - 1).coerceAtLeast(0)
        seekPosition = value.coerceIn(0, seekMax)
        controls.update()
    }

    interface CallBack {
        fun openBookInfoActivity()
        fun upSystemUiVisibility(menuIsVisible: Boolean)
        fun skipToPage(index: Int)
    }

}
