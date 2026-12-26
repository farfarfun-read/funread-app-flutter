package com.farfarfun.funread.ui.book.audio

import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.constant.AppLog
import android.content.Intent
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
        val target = viewModel.tocBook
        viewModel.tocBook = null
        if (it != null && target != null && target == AudioPlay.book?.bookUrl &&
            (it.first != AudioPlay.durChapterIndex || it.second == 0)) {
            AudioPlay.skipTo(it.first)
        }
    }
    private val sourceEditResult =
        registerForActivityResult(StartActivityContract(BookSourceEditActivity::class.java)) {
            val source = viewModel.editingSource
            viewModel.editingSource = null
            if (it.resultCode == RESULT_OK && source != null && source == AudioPlay.book?.origin) {
                viewModel.initData(intent)
            }
        }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        viewModel.tocBook = null
        viewModel.editingSource = null
        viewModel.initData(intent)
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        AudioPlay.register(this)
        viewModel.titleData.observe(this) {
            intent.putExtra("bookUrl", AudioPlay.book?.bookUrl)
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
            "copyUrl" -> sendToClip(AudioPlay.durPlayUrl)
            "editSource" -> AudioPlay.bookSource?.let {
                viewModel.editingSource = it.bookSourceUrl
                sourceEditResult.launch {
                    putExtra("sourceUrl", it.bookSourceUrl)
                }
            }

            "log" -> showDialogFragment<AppLogDialog>()
        }
    }

    override fun openChapters() {
        AudioPlay.book?.let {
            viewModel.tocBook = it.bookUrl
            tocActivityResult.launch(it.bookUrl)
        }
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
            viewModel.executeLazy(scope = lifecycleScope) {
                checkNotNull(previous).switchSourceTo(book, toc, requireStored = true, batchSource = source.bookSourceUrl)
            }.onError {
                AppLog.put("换源失败\n$it", it, true)
            }.onSuccess {
                if (AudioPlay.book !== previous) return@onSuccess
                startActivityForBook(book)
                finish()
            }.start()
        }
    }

    override fun finish() {
        finishReader(AudioPlay::book, AudioPlay::inBookshelf, viewModel::removeFromBookshelf) { super.finish() }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (!isChangingConfigurations && AudioPlay.callback === this && AudioPlay.status != Status.PLAY) {
            AudioPlay.stop()
        }
        AudioPlay.unregister(this)
    }

    override fun observeLiveBus() {
        super.observeLiveBus()
        observeEvent<Boolean>(EventBus.MEDIA_BUTTON) { if (it) playButton() }
    }
}
