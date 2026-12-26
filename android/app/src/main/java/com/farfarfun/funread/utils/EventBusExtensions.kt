package com.farfarfun.funread.utils

import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.Observer

private class Event(val data: Any?)
private val channels = mutableMapOf<String, MutableLiveData<Event>>()
private fun channel(tag: String) = channels.getOrPut(tag) { MutableLiveData() }

fun postEvent(tag: String, event: Any?) = runOnUI {
    // Setting value on the main thread preserves successive progress updates.
    LogUtils.d("EventBus") { "post $tag" }
    channel(tag).value = Event(event)
}

internal inline fun <reified T> LifecycleOwner.observeEvent(tag: String, crossinline observer: (T) -> Unit) {
    subscribe(tag, false) { if (it is T) observer(it) }
}

internal inline fun <reified T> LifecycleOwner.observeEventSticky(tag: String, crossinline observer: (T) -> Unit) {
    subscribe(tag, true) { if (it is T) observer(it) }
}

internal fun LifecycleOwner.subscribe(tag: String, replay: Boolean, receive: (Any?) -> Unit) {
    val source = channel(tag)
    var skip = if (replay) null else source.value
    val listener = Observer<Event> { event ->
        if (event !== skip) receive(event.data)
        skip = null
    }
    // Playback and downloads must continue to reach a stopped activity until destruction.
    lifecycle.addObserver(object : DefaultLifecycleObserver {
        override fun onCreate(owner: LifecycleOwner) = source.observeForever(listener)
        override fun onDestroy(owner: LifecycleOwner) = source.removeObserver(listener)
    })
}
