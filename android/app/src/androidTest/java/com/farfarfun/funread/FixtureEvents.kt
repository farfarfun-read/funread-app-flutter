package com.farfarfun.funread

import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.observeEventSticky
import com.farfarfun.funread.utils.postEvent
import com.jeremyliao.liveeventbus.LiveEventBus
import org.junit.Assert.assertEquals

internal val fixtureApp get() = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext

internal inline fun <reified T : Any> LifecycleOwner.fixtureEvent(tag: String, crossinline action: (T) -> Unit) {
    val args = InstrumentationRegistry.getArguments()
    val phase = args.getString("phase") ?: args.getString("mangaPhase")
    if (phase in setOf("original", "repeat", "warm")) {
        LiveEventBus.get<T>(tag, T::class.java).observe(this) { action(it) }
    } else {
        observeEvent<T>(tag) { action(it) }
    }
}

internal fun checkServiceEvents() {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val tag = "fixture-playback"
    val sticky = mutableListOf<Int>()
    val regular = mutableListOf<Int>()
    val owner = object : LifecycleOwner {
        override val lifecycle = LifecycleRegistry(this)
    }
    instrumentation.runOnMainSync {
        owner.lifecycle.currentState = Lifecycle.State.CREATED
        postEvent(tag, 4)
        owner.observeEventSticky<Int>(tag) { sticky.add(it) }
        owner.observeEvent<Int>(tag) { regular.add(it) }
        owner.lifecycle.currentState = Lifecycle.State.STARTED
        owner.lifecycle.currentState = Lifecycle.State.CREATED
    }
    for (event in listOf(4, 5, 5, 6)) postEvent(tag, event)
    instrumentation.runOnMainSync {
        owner.lifecycle.currentState = Lifecycle.State.DESTROYED
        postEvent(tag, 7)
        assertEquals(listOf(4, 4, 5, 5, 6), sticky)
        assertEquals(listOf(4, 5, 5, 6), regular)
        val next = object : LifecycleOwner {
            override val lifecycle = LifecycleRegistry(this)
        }
        next.lifecycle.currentState = Lifecycle.State.CREATED
        next.observeEventSticky<Int>(tag) { sticky.add(it) }
        assertEquals(7, sticky.last())
        next.lifecycle.currentState = Lifecycle.State.DESTROYED
    }
}
