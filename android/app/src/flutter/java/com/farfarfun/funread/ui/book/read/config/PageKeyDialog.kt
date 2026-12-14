package com.farfarfun.funread.ui.book.read.config

import android.app.Dialog
import android.content.Context
import android.view.KeyEvent
import com.farfarfun.funread.R
import com.farfarfun.funread.base.readerChannel
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.hideSoftInput
import com.farfarfun.funread.utils.setLayout
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel

class PageKeyDialog(context: Context) : Dialog(context) {
    private val panel = FlutterView(context, FlutterTextureView(context))
    private lateinit var engine: FlutterEngine
    private lateinit var channel: MethodChannel
    private var editing = false
    private lateinit var scope: CoroutineScope

    init {
        setContentView(panel)
    }

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 320.dpToPx())
        scope = MainScope()
        engine = FlutterEngine(context)
        panel.attachToFlutterEngine(engine)
        val labels = mapOf(
            "title" to R.string.custom_page_key, "prev" to R.string.prev_page_key,
            "next" to R.string.next_page_key, "help" to R.string.page_key_set_help,
            "reset" to R.string.reset
        )
        channel = context.readerChannel(engine, scope, "pageKeys", labels, {
            mapOf("button" to context.getCompatColor(R.color.btn_bg_press),
                "titleColor" to android.widget.TextView(context).currentTextColor,
                "prev" to context.getPrefString(PreferKey.prevKeys).orEmpty(),
                "next" to context.getPrefString(PreferKey.nextKeys).orEmpty())
        }) { call ->
            when (call.method) {
                "height" -> {
                    val decor = requireNotNull(window).decorView
                    setLayout(0.9f, (call.arguments as Int).dpToPx() + decor.paddingTop + decor.paddingBottom)
                }
                "editing" -> editing = call.arguments == true
                "save" -> {
                    context.defaultSharedPreferences.edit()
                        .putString(PreferKey.prevKeys, call.argument<String>("prev")!!)
                        .putString(PreferKey.nextKeys, call.argument<String>("next")!!)
                        .apply()
                    panel.post { dismiss() }
                }
                else -> error("Unknown page key action")
            }
            null
        }
        engine.navigationChannel.setInitialRoute("/pageKeys")
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine.lifecycleChannel.appIsResumed()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (editing && keyCode != KeyEvent.KEYCODE_BACK && keyCode != KeyEvent.KEYCODE_DEL) {
            channel.invokeMethod("key", keyCode)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onStop() {
        panel.hideSoftInput()
        editing = false
        channel.setMethodCallHandler(null)
        scope.cancel()
        panel.detachFromFlutterEngine()
        engine.destroy()
        super.onStop()
    }
}
