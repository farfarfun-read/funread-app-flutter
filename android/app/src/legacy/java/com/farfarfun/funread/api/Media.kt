package com.farfarfun.funread.api

import android.media.AudioManager
import android.view.KeyEvent

internal fun mediaKey(action: Int, code: Int, chapters: Boolean): MediaCommand {
    if (action != KeyEvent.ACTION_DOWN) return MediaCommand.Ignore
    return when (code) {
        KeyEvent.KEYCODE_MEDIA_PREVIOUS -> if (chapters) MediaCommand.PrevChapter else MediaCommand.PrevParagraph
        KeyEvent.KEYCODE_MEDIA_NEXT -> if (chapters) MediaCommand.NextChapter else MediaCommand.NextParagraph
        else -> MediaCommand.Toggle
    }
}

// Keep the native media-key mapping for toggles and chapter/paragraph preferences.
// Dedicated transport keys convey a desired state, including on repeated Bluetooth broadcasts.
internal fun playbackKey(
    action: Int, key: Int, repeat: Int, chapters: Boolean, audio: Boolean
): MediaCommand {
    if (action != KeyEvent.ACTION_DOWN || repeat != 0) return MediaCommand.Ignore
    return when (key) {
        KeyEvent.KEYCODE_MEDIA_PLAY -> MediaCommand.Play
        KeyEvent.KEYCODE_MEDIA_PAUSE -> MediaCommand.Pause
        KeyEvent.KEYCODE_MEDIA_STOP -> MediaCommand.Stop
        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_HEADSETHOOK,
        KeyEvent.KEYCODE_MEDIA_PREVIOUS, KeyEvent.KEYCODE_MEDIA_NEXT -> mediaKey(action, key, audio || chapters)
        else -> MediaCommand.Ignore
    }
}

internal fun audioSeek(position: Long, duration: Int, fallback: Int = 0): Int {
    val millis = audioMillis(position, fallback)
    return if (duration > 0) millis.coerceAtMost(duration) else millis
}

internal fun playbackMinutes(value: Int) = value.coerceIn(0, 180)

internal fun playbackRate(current: Float, delta: Float): Float {
    val value = current + delta
    return if (value.isFinite() && value > 0f) value else current
}

internal fun speechControl(running: Boolean, paused: Boolean, scroll: Boolean, moved: Boolean) = when {
    running && !paused -> SpeechControl.Pause
    running && !(scroll && moved) -> SpeechControl.Resume
    scroll -> SpeechControl.StartAtVisibleLine
    else -> SpeechControl.Start
}

internal fun mediaButton(
    speech: Int, audio: Int, key: Boolean, enabled: Boolean, reader: Boolean,
    afterExit: Boolean, active: Boolean
) = when {
    speech != 0 -> if (speech == 1) MediaAction.PauseBoth else MediaAction.ResumeBoth
    audio != 0 -> if (audio == 1) MediaAction.PauseAudio else MediaAction.ResumeAudio
    key && !enabled -> MediaAction.Ignore
    reader -> MediaAction.NotifyReader
    afterExit || active || !key -> MediaAction.Start
    else -> MediaAction.Ignore
}

internal fun focusAction(change: Int, paused: Boolean, resume: Boolean, ignore: Boolean) =
    if (ignore) 0 else when (change) {
        AudioManager.AUDIOFOCUS_GAIN -> if (resume) change else 0
        AudioManager.AUDIOFOCUS_LOSS -> change
        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> if (paused) 0 else change
        else -> 0
    }

internal fun audioAction(status: Int, ready: Boolean, navigation: Int) = when {
    status == 1 -> AudioAction.Pause
    status == 3 -> AudioAction.Resume
    !ready -> AudioAction.Resolve
    navigation and 4 != 0 -> AudioAction.Replay
    else -> AudioAction.Play
}

internal fun nextAudioMode(mode: Int) = if (mode in 0..2) mode + 1 else 0

internal fun audioMillis(value: Long, fallback: Int = 0) =
    if (value < 0) fallback.coerceAtLeast(0) else value.coerceAtMost(Int.MAX_VALUE.toLong()).toInt()

internal fun audioNavigation(index: Int, total: Int, position: Int, duration: Int): Int {
    if (index !in 0 until total) return 0
    var flags = if (index > 0) 1 else 0
    if (index < total - 1) flags += 2 else if (position == duration) flags += 4
    return flags
}

internal fun nextAudio(mode: Int, current: Int, count: Int, draw: Int): Int {
    if (current !in 0 until count) return -1
    return when (mode) {
        0 -> if (current + 1 < count) current + 1 else -1
        1 -> current
        2 -> if (draw in 0 until count) draw else -1
        3 -> (current + 1) % count
        else -> -1
    }
}

private val notReadAloudRegex = Regex("^(\\s|\\p{C}|\\p{P}|\\p{Z}|\\p{S})+$")
internal fun silentParagraph(text: String) = text.matches(notReadAloudRegex)
