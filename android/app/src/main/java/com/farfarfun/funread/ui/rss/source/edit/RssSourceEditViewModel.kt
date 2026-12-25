package com.farfarfun.funread.ui.rss.source.edit

import android.app.Application
import com.farfarfun.funread.api.editedRssSource
import com.farfarfun.funread.api.importRssDraft
import com.farfarfun.funread.api.saveRssSourceEdit
import com.farfarfun.funread.base.SourceEditViewModel
import com.farfarfun.funread.data.entities.RssSource

class RssSourceEditViewModel(application: Application) : SourceEditViewModel<RssSource>(
    application, ::editedRssSource, ::saveRssSourceEdit, { importRssDraft(it) }
)
