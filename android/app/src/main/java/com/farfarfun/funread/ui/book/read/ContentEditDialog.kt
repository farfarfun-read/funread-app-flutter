package com.farfarfun.funread.ui.book.read

import android.app.Application
import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.viewModels
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ChapterEdit
import com.farfarfun.funread.api.readerChapter
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.databinding.DialogContentEditBinding
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

class ContentEditDialog : BaseDialogFragment(R.layout.dialog_content_edit) {
    val binding by viewBinding(DialogContentEditBinding::bind)
    val viewModel by viewModels<ContentEditViewModel>()
    private lateinit var editor: ChapterEditor
    internal var chapterTitle = ""
        private set

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        chapterTitle = viewModel.edit?.chapter?.getDisplayTitle() ?: ReadBook.curTextChapter?.title.orEmpty()
        editor = ChapterEditor.attach(this)
        viewModel.loading.observe(viewLifecycleOwner) { editor.loading(this, it) }
        viewModel.contentChanged.observe(viewLifecycleOwner) {
            viewModel.content?.let { text -> editor.display(text, if (it) 0 else ReadBook.durChapterPos) }
        }
        if (viewModel.content == null) viewModel.load(false)
    }

    internal fun requestTitleEdit() {
        val model = viewModel
        val draft = model.edit ?: return
        if (model.loading.value == true || model.saving) return
        editor.editTitle(this, draft.chapter.title) { title ->
            if (model.edit !== draft || model.loading.value == true || model.saving) return@editTitle
            model.loading.value = true
            isCancelable = false
            model.executeLazy { draft.rename(title) }.onSuccess {
                model.edit = it
                it.refreshReader()
                if (view != null) {
                    chapterTitle = it.chapter.getDisplayTitle()
                    editor.updateTitle(chapterTitle)
                }
            }.onError { AppLog.put("修改章节标题失败", it, true) }.onFinally {
                isCancelable = true
                model.loading.value = false
            }.start()
        }
    }

    internal fun action(id: Int) {
        if (viewModel.loading.value == true || viewModel.saving) return
        when (id) {
            R.id.menu_save -> save(close = true)
            R.id.menu_reset -> viewModel.load(true)
            R.id.menu_copy_all -> requireContext().sendToClip("$chapterTitle\n${editor.text.orEmpty()}")
        }
    }

    override fun onCancel(dialog: DialogInterface) {
        super.onCancel(dialog)
        save(close = false)
    }

    private fun save(close: Boolean) {
        val model = viewModel
        val draft = model.edit ?: return
        val content = editor.text ?: return
        if (model.saving) return
        model.saving = true
        model.loading.value = true
        // v1.3.1 saves on system dismissal too. That write must outlive the dialog.
        Coroutine.async(start = kotlinx.coroutines.CoroutineStart.LAZY) {
            draft.save(content)
        }.onSuccess {
            draft.refreshReader()
            if (close && isAdded) dismissAllowingStateLoss()
        }.onError {
            AppLog.put("保存正文失败", it, true)
        }.onFinally {
            model.saving = false
            model.loading.value = false
        }.start()
    }

    class ContentEditViewModel(application: Application) : BaseViewModel(application) {
        val loading = MutableLiveData<Boolean>(false)
        val contentChanged = MutableLiveData<Boolean>()
        internal var edit: ChapterEdit? = null
        var content: String? = null
        var saving = false

        fun load(reset: Boolean) {
            if (loading.value == true || saving) return
            val book = edit?.book ?: ReadBook.book?.copy() ?: return
            val index = edit?.chapter?.index ?: ReadBook.durChapterIndex
            loading.value = true
            executeLazy {
                val draft = edit ?: ChapterEdit(book, checkNotNull(readerChapter(book.bookUrl, index)))
                draft to draft.load(reset)
            }.onSuccess { (draft, text) ->
                edit = draft
                content = text
                contentChanged.value = reset
                if (reset) draft.refreshReader()
            }.onError {
                AppLog.put("读取章节失败", it, true)
            }.onFinally {
                loading.value = false
            }.start()
        }
    }
}

private fun ChapterEdit.refreshReader() {
    if (ReadBook.book?.bookUrl == book.bookUrl && ReadBook.durChapterIndex == chapter.index) {
        ReadBook.loadContent(chapter.index, resetPageOffset = false)
    }
}
