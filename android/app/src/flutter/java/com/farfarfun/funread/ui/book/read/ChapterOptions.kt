package com.farfarfun.funread.ui.book.read

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall
import java.time.LocalDate

internal fun BaseReadBookActivity.editChapters(simulation: Boolean) {
    val book = ReadBook.book ?: return
    showDialogFragment<ChapterOptions> {
        putString("book", book.bookUrl)
        putBoolean("simulation", simulation)
        putInt("start", if (simulation) book.getStartChapter() else book.durChapterIndex + 1)
        putInt("value", if (simulation) book.getDailyChapters() else book.totalChapterNum)
        putBoolean("enabled", book.getReadSimulating())
        putString("date", (book.getStartDate() ?: LocalDate.now()).toString())
    }
}

class ChapterOptions : ReaderFormDialog() {
    override fun panel() = Panel()

    class Panel : ReaderFormDialog.Editor("chapterOptions") {
        private val host get() = requireParentFragment() as ChapterOptions
        private val args get() = host.requireArguments()
        private val simulation get() = args.getBoolean("simulation")
        private var closed = false

        override val labels get() = mapOf(
            "title" to if (simulation) R.string.simulated_reading else R.string.offline_cache,
            "enabled" to R.string.switch_on, "date" to R.string.start_from,
            "first" to R.string.start_chapter, "daily" to R.string.daily_chapters,
            "chapter" to R.string.chapter, "to" to R.string.to,
            "start" to R.string.start, "end" to R.string.end,
            "ok" to android.R.string.ok, "cancel" to android.R.string.cancel
        )

        override fun settings() = mapOf(
            "card" to requireContext().getColor(R.color.background_card),
            "border" to requireContext().getColor(R.color.btn_bg_press),
            "simulation" to simulation, "enabled" to args.getBoolean("enabled"),
            "date" to args.getString("date").orEmpty(),
            "start" to args.getInt("start"), "value" to args.getInt("value")
        )

        override suspend fun handle(call: MethodCall) {
            if (closed) return
            when (call.method) {
                "openDate" -> capturePickerBack(host.dialog)
                "closeDate" -> releasePickerBack()
                "cancel", "save" -> {
                    val activity = requireActivity() as BaseReadBookActivity
                    val book = ReadBook.book
                    if (call.method == "save" && book != null && book.bookUrl == args.getString("book")) {
                        fun field(key: String): Int {
                            val text = requireNotNull(call.argument<String>(key))
                            require(text.length <= 5 && text.all { it in '0'..'9' })
                            return text.toIntOrNull() ?: -1
                        }
                        val (start, value) = checkNotNull(NativeCore.chapterOptions(
                            simulation, field("start"), field("value"), book.totalChapterNum
                        ))
                        if (simulation) {
                            val date = LocalDate.parse(requireNotNull(call.argument<String>("date")))
                            activity.saveSimulation(book, start, value, date, requireNotNull(call.argument<Boolean>("enabled")))
                        } else {
                            CacheBook.start(activity, book, start, value)
                        }
                    }
                    closed = true
                    host.dismissAllowingStateLoss()
                }
                else -> error("Unknown chapter option")
            }
        }
    }
}
