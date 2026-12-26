package com.farfarfun.funread.ui.book.audio

import android.annotation.SuppressLint
import android.os.Build
import android.view.Menu
import android.view.MenuItem
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.help.config.AppConfig
import android.view.Gravity
import android.widget.SeekBar
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.constant.Theme
import com.farfarfun.funread.databinding.ActivityAudioPlayBinding
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.ui.widget.seekbar.SeekBarChangeListener
import com.farfarfun.funread.utils.applyNavigationBarPadding
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.invisible
import com.farfarfun.funread.utils.observeEventSticky
import com.farfarfun.funread.utils.toDurationTime
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import splitties.views.onLongClick
import java.util.Locale

abstract class AudioPlayerView :
    VMBaseActivity<ActivityAudioPlayBinding, AudioPlayViewModel>(toolBarTheme = Theme.Dark), AudioPlay.CallBack {
    override val binding by viewBinding(ActivityAudioPlayBinding::inflate)
    protected abstract fun playButton()
    protected abstract fun openChapters()
    private val timerSliderPopup by lazy { TimerSliderPopup(this) }
    private var adjustProgress = false
    private var playMode = AudioPlay.PlayMode.LIST_END_STOP

    protected abstract fun audioAction(action: String)

    protected fun upBookTitle(title: String) {
        binding.titleBar.title = title
    }

    protected fun upCover(path: String?) {
        BookCover.load(this, path, sourceOrigin = AudioPlay.bookSource?.bookSourceUrl) {
            BookCover.loadBlur(this, path, sourceOrigin = AudioPlay.bookSource?.bookSourceUrl)
                .into(binding.ivBg)
        }.into(binding.ivCover)
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.audio_play, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onMenuOpened(featureId: Int, menu: Menu): Boolean {
        menu.findItem(R.id.menu_login)?.isVisible = !AudioPlay.bookSource?.loginUrl.isNullOrBlank()
        menu.findItem(R.id.menu_wake_lock)?.isChecked = AppConfig.audioPlayUseWakeLock
        return super.onMenuOpened(featureId, menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        audioAction(when (item.itemId) {
            R.id.menu_change_source -> "changeSource"
            R.id.menu_login -> "login"
            R.id.menu_wake_lock -> "wakeLock"
            R.id.menu_copy_audio_url -> "copyUrl"
            R.id.menu_edit_source -> "editSource"
            R.id.menu_log -> "log"
            else -> return super.onCompatOptionsItemSelected(item)
        })
        return true
    }

    protected fun initView() {
        binding.titleBar.setBackgroundResource(R.color.transparent)
        binding.ivPlayMode.setOnClickListener {
            AudioPlay.changePlayMode()
        }

        observeEventSticky<AudioPlay.PlayMode>(EventBus.PLAY_MODE_CHANGED) {
            playMode = it
            updatePlayModeIcon()
        }

        binding.fabPlayStop.setOnClickListener {
            playButton()
        }
        binding.fabPlayStop.onLongClick {
            AudioPlay.stop()
        }
        binding.ivSkipNext.setOnClickListener {
            AudioPlay.next()
        }
        binding.ivSkipPrevious.setOnClickListener {
            AudioPlay.prev()
        }
        binding.playerProgress.setOnSeekBarChangeListener(object : SeekBarChangeListener {
            private var track = -1L

            override fun onProgressChanged(seekBar: SeekBar, progress: Int, fromUser: Boolean) {
                binding.tvDurTime.text = progress.toDurationTime()
            }

            override fun onStartTrackingTouch(seekBar: SeekBar) {
                track = AudioPlay.revision
                adjustProgress = true
            }

            override fun onStopTrackingTouch(seekBar: SeekBar) {
                adjustProgress = false
                if (track == AudioPlay.revision) AudioPlay.adjustProgress(seekBar.progress)
                else seekBar.progress = AudioPlay.durChapterPos
            }
        })
        binding.ivChapter.setOnClickListener {
            openChapters()
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            binding.ivFastRewind.invisible()
            binding.ivFastForward.invisible()
        }
        binding.ivFastForward.setOnClickListener {
            AudioPlay.adjustSpeed(0.1f)
        }
        binding.ivFastRewind.setOnClickListener {
            AudioPlay.adjustSpeed(-0.1f)
        }
        binding.ivTimer.setOnClickListener {
            timerSliderPopup.showAsDropDown(it, 0, (-100).dpToPx(), Gravity.TOP)
        }
        binding.llPlayMenu.applyNavigationBarPadding()
    }

    private fun updatePlayModeIcon() {
        binding.ivPlayMode.setImageResource(playMode.iconRes)
    }

    @SuppressLint("SetTextI18n")
    override fun observeLiveBus() {
        observeEventSticky<Int>(EventBus.AUDIO_STATE) {
            if (it == Status.PLAY) {
                binding.fabPlayStop.setImageResource(R.drawable.ic_pause_24dp)
            } else {
                binding.fabPlayStop.setImageResource(R.drawable.ic_play_24dp)
            }
        }
        observeEventSticky<String>(EventBus.AUDIO_SUB_TITLE) {
            binding.tvSubTitle.text = it
            binding.ivSkipPrevious.isEnabled = AudioPlay.durChapterIndex > 0
            binding.ivSkipNext.isEnabled =
                AudioPlay.durChapterIndex < AudioPlay.simulatedChapterSize - 1
        }
        observeEventSticky<Int>(EventBus.AUDIO_SIZE) {
            binding.playerProgress.max = it
            binding.tvAllTime.text = it.toDurationTime()
        }
        observeEventSticky<Int>(EventBus.AUDIO_PROGRESS) {
            if (!adjustProgress) binding.playerProgress.progress = it
            binding.tvDurTime.text = it.toDurationTime()
        }
        observeEventSticky<Int>(EventBus.AUDIO_BUFFER_PROGRESS) {
            binding.playerProgress.secondaryProgress = it

        }
        observeEventSticky<Float>(EventBus.AUDIO_SPEED) {
            binding.tvSpeed.text = String.format(Locale.ROOT, "%.1fX", it)
            binding.tvSpeed.visible()
        }
        observeEventSticky<Int>(EventBus.AUDIO_DS) {
            binding.tvTimer.text = "${it}m"
            binding.tvTimer.visible(it > 0)
        }
    }

    override fun upLoading(loading: Boolean) {
        runOnUiThread {
            binding.progressLoading.visible(loading)
        }
    }

}
