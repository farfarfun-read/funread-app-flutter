package com.farfarfun.funread.ui.book.source.edit

import android.app.Application
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.importBookDraft
import com.farfarfun.funread.api.saveBookSourceEdit
import com.farfarfun.funread.base.SourceEditViewModel
import com.farfarfun.funread.data.entities.BookSource

class BookSourceEditViewModel(application: Application) : SourceEditViewModel<BookSource>(
    application, ::editedBookSource, ::saveBookSourceEdit, { importBookDraft(it) }
)
