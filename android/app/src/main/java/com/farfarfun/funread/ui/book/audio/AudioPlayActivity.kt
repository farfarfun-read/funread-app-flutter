package com.farfarfun.funread.ui.book.audio

import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.constant.AppLog
import android.os.Bundle
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.finishReader
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.book.changesource.ChangeBookSourceDialog
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.book.toc.TocActivityResult
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.StartActivityContract
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.startActivityForBook

class AudioPlayActivity : AudioPlayerView(), ChangeBookSourceDialog.CallBack {
    override val viewModel by viewModels<AudioPlayViewModel>()

    private val tocActivityResult = registerForActivityResult(TocActivityResult()) {
        it?.let {
            if (it.first != AudioPlay.book?.durChapterIndex
                || it.second == 0
            ) {
                AudioPlay.skipTo(it.first)
            }
        }
    }
    private val sourceEditResult =
        registerForActivityResult(StartActivityContract(BookSourceEditActivity::class.java)) {
            if (it.resultCode == RESULT_OK) {
                viewModel.upSource()
            }
        }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        AudioPlay.register(this)
        viewModel.titleData.observe(this) {
            upBookTitle(it)
        }
        viewModel.coverData.observe(this) {
            upCover(it)
        }
        viewModel.initData(intent)
        initView()
    }

    override fun audioAction(action: String) {
        when (action) {
            "changeSource" -> AudioPlay.book?.let {
                showDialogFragment(ChangeBookSourceDialog(it.name, it.author))
            }

            "login" -> AudioPlay.bookSource?.let {
                startActivity<SourceLoginActivity> {
                    putExtra("type", "bookSource")
                    putExtra("key", it.bookSourceUrl)
                }
            }

            "wakeLock" -> AppConfig.audioPlayUseWakeLock = !AppConfig.audioPlayUseWakeLock
            "copyUrl" -> sendToClip(AudioPlayService.url)
            "editSource" -> AudioPlay.bookSource?.let {
                sourceEditResult.launch {
                    putExtra("sourceUrl", it.bookSourceUrl)
                }
            }

            "log" -> showDialogFragment<AppLogDialog>()
        }
    }

    override fun openChapters() {
        AudioPlay.book?.let { tocActivityResult.launch(it.bookUrl) }
    }

    override fun playButton() = AudioPlay.playButton()

    override val oldBook: Book?
        get() = AudioPlay.book

    override fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        if (book.isAudio) {
            viewModel.changeTo(source, book, toc)
        } else {
            AudioPlay.stop()
            val previous = AudioPlay.book
            viewModel.execute(scope = lifecycleScope) {
                checkNotNull(previous).switchSourceTo(book, toc, requireStored = true, batchSource = source.bookSourceUrl)
            }.onError {
                AppLog.put("换源失败\n$it", it, true)
            }.onSuccess {
                startActivityForBook(book)
                finish()
            }
        }
    }

    override fun finish() {
        finishReader(AudioPlay::book, AudioPlay::inBookshelf, viewModel::removeFromBookshelf) { super.finish() }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (AudioPlay.status != Status.PLAY) {
            AudioPlay.stop()
        }
        AudioPlay.unregister(this)
    }

    override fun observeLiveBus() {
        super.observeLiveBus()
        observeEvent<Boolean>(EventBus.MEDIA_BUTTON) { if (it) playButton() }
    }
}
