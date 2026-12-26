package com.farfarfun.funread.base

import android.app.Dialog
import android.content.Context
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel

abstract class ReaderWindow(context: Context, private val page: String) : Dialog(context) {
    protected val panel = FlutterView(context, FlutterTextureView(context))
    protected lateinit var channel: MethodChannel
    private lateinit var engine: FlutterEngine
    private lateinit var scope: CoroutineScope
    protected open val labels: Map<String, Int> = emptyMap()
    protected abstract fun settings(): Map<String, Any>
    protected abstract fun handle(call: MethodCall)

    init {
        panel.useFlutterFocusHighlight()
        setContentView(panel)
    }

    override fun onStart() {
        super.onStart()
        scope = MainScope()
        engine = FlutterEngine(context)
        panel.attachToFlutterEngine(engine)
        channel = context.readerChannel(engine, scope, page, labels, ::settings) { handle(it) }
        engine.navigationChannel.setInitialRoute("/$page")
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine.lifecycleChannel.appIsResumed()
    }

    override fun onStop() {
        channel.setMethodCallHandler(null)
        scope.cancel()
        panel.detachFromFlutterEngine()
        engine.destroy()
        super.onStop()
    }
}
