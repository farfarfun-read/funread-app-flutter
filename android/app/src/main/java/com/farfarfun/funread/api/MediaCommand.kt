package com.farfarfun.funread.api

internal enum class AudioAction { Pause, Resume, Resolve, Replay, Play }
internal enum class MediaCommand { Ignore, PrevChapter, NextChapter, PrevParagraph, NextParagraph, Toggle }
internal enum class MediaAction { Ignore, PauseBoth, ResumeBoth, PauseAudio, ResumeAudio, NotifyReader, Start }

internal fun speechText(text: String) = if (silentParagraph(text)) "" else text
