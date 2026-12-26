package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.api.ttsImports
import com.farfarfun.funread.data.entities.HttpTTS

class ImportHttpTtsDialog() : ImportDialog<HttpTTS, HttpTTS>(R.string.import_tts, ttsImports) {
    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        initSource(source, finishOnDismiss)
    }
}
