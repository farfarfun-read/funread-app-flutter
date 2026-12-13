package com.farfarfun.funread.ui.main.bookshelf

import android.content.Context
import android.view.MotionEvent
import android.view.View
import android.widget.ImageView
import com.bumptech.glide.Glide
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.ui.widget.image.CoverImageView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class ShelfPane : ReaderTab("shelf") {
    private val host get() = requireParentFragment() as ShelfHost
    override val labels = mapOf("empty" to R.string.bookshelf_empty, "cover" to R.string.img_cover)
    override fun settings() = mapOf("shelf" to host.snapshot())
    override fun shouldAttachEngineToActivity() = true

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory("funread/cover", Covers())
    }

    override suspend fun handle(call: MethodCall) = host.action(call)

    fun update(state: Map<String, Any>) {
        channel.invokeMethod("update", state)
        // Let the outer ViewPager take over at the first and last shelf tabs.
        val index = state["position"] as Int
        val count = state["count"] as Int
        var start = 0f
        view?.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    start = event.x
                    if (count > 1) view.parent.requestDisallowInterceptTouchEvent(true)
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.x - start
                    if ((index == 0 && dx > 0) || (index == count - 1 && dx < 0)) {
                        view.parent.requestDisallowInterceptTouchEvent(false)
                    }
                }
            }
            false
        }
    }

    fun scrollToTop() = channel.invokeMethod("top", null)

    internal class Covers : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            val item = args as Map<*, *>
            val cover = CoverImageView(context).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                load(item["cover"] as String?, item["name"] as String?, item["author"] as String?,
                    item["wifi"] == true, item["origin"] as String?)
            }
            return object : PlatformView {
                override fun getView(): View = cover
                override fun dispose() {
                    Glide.with(context.applicationContext).clear(cover)
                }
            }
        }
    }
}
