package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun mediaKey(action: Int, code: Int, chapters: Boolean) =
    MediaCommand.entries[NativeCore.mediaKey(action, code, chapters)]

internal fun playbackKey(action: Int, key: Int, repeat: Int, chapters: Boolean, audio: Boolean) =
    MediaCommand.entries[NativeCore.playbackKey(action, key, repeat, chapters, audio)]

internal fun audioSeek(position: Long, duration: Int, fallback: Int = 0) =
    NativeCore.audioSeek(position, duration, fallback)

internal fun playbackMinutes(value: Int) = NativeCore.playbackMinutes(value)

internal fun playbackRate(current: Float, delta: Float) = NativeCore.playbackRate(current, delta)

internal fun speechControl(running: Boolean, paused: Boolean, scroll: Boolean, moved: Boolean) =
    SpeechControl.entries[NativeCore.speechControl(running, paused, scroll, moved)]

internal fun mediaButton(
    speech: Int, audio: Int, key: Boolean, enabled: Boolean, reader: Boolean,
    afterExit: Boolean, active: Boolean
) = MediaAction.entries[NativeCore.mediaButton(speech, audio, key, enabled, reader, afterExit, active)]

internal fun focusAction(change: Int, paused: Boolean, resume: Boolean, ignore: Boolean) =
    NativeCore.focusAction(change, paused, resume, ignore)

internal fun audioAction(status: Int, ready: Boolean, navigation: Int) =
    AudioAction.entries[NativeCore.audioAction(status, ready, navigation)]

internal fun nextAudioMode(mode: Int) = NativeCore.nextAudioMode(mode)

internal fun audioMillis(value: Long, fallback: Int = 0) = NativeCore.audioMillis(value, fallback)

internal fun audioNavigation(index: Int, total: Int, position: Int, duration: Int) =
    NativeCore.audioNavigation(index, total, position, duration)

internal fun nextAudio(mode: Int, current: Int, count: Int, draw: Int) =
    NativeCore.nextAudio(mode, current, count, draw)

internal fun silentParagraph(text: String): Boolean {
    // Use the device's Unicode version. A trailing low surrogate has type Cs, also silent.
    val types = ByteArray(text.length) { Character.getType(text.codePointAt(it)).toByte() }
    return NativeCore.silentParagraph(types)
}
