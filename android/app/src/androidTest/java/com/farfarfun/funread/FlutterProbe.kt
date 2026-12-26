package com.farfarfun.funread

import androidx.fragment.app.Fragment
import com.farfarfun.funread.R
import io.flutter.embedding.android.FlutterFragment
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CompletableFuture

internal fun inspectFlutterPhoto(
    dialog: Fragment, method: String, degrees: Double?, result: CompletableFuture<List<*>>
) {
    val pane = checkNotNull(dialog.childFragmentManager.findFragmentById(R.id.photo_view))
    inspectFlutter(pane, "photo", method, degrees, result)
}

internal fun inspectFlutter(
    fragment: Fragment, screen: String, method: String, args: Any?, result: CompletableFuture<List<*>>
) {
    val pane = fragment as FlutterFragment
    val messenger = checkNotNull(pane.flutterEngine).dartExecutor.binaryMessenger
    MethodChannel(messenger, "funread/$screen").invokeMethod(method, args, object : MethodChannel.Result {
        override fun success(value: Any?) { result.complete(value as List<*>) }
        override fun error(code: String, message: String?, details: Any?) {
            result.completeExceptionally(IllegalStateException("$code $message"))
        }
        override fun notImplemented() { result.completeExceptionally(IllegalStateException(method)) }
    })
}
