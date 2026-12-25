package com.farfarfun.funread.ui.book.read

import android.app.DatePickerDialog
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogDownloadChoiceBinding
import com.farfarfun.funread.databinding.DialogSimulatedReadingBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.model.ReadBook
import java.time.LocalDate

internal fun BaseReadBookActivity.editChapters(simulation: Boolean) {
    val book = ReadBook.book ?: return
    if (!simulation) {
        alert(titleResource = R.string.offline_cache) {
            val form = DialogDownloadChoiceBinding.inflate(layoutInflater)
            form.editStart.setText((book.durChapterIndex + 1).toString())
            form.editEnd.setText(book.totalChapterNum.toString())
            customView { form.root }
            okButton {
                val start = form.editStart.text.toString().toIntOrNull() ?: 0
                val end = form.editEnd.text.toString().toIntOrNull() ?: book.totalChapterNum
                if (ReadBook.book === book) CacheBook.start(this@editChapters, book, start - 1, end - 1)
            }
            cancelButton()
        }
        return
    }
    val form = DialogSimulatedReadingBinding.inflate(layoutInflater)
    form.srEnabled.isChecked = book.getReadSimulating()
    form.editStart.setText(book.getStartChapter().toString())
    form.editNum.setText(book.getDailyChapters().toString())
    var date = book.getStartDate() ?: LocalDate.now()
    form.startDate.apply {
        setText(date.toString())
        isFocusable = false
        isCursorVisible = false
        setOnClickListener {
            DatePickerDialog(context, { _, year, month, day ->
                date = LocalDate.of(year, month + 1, day)
                setText(date.toString())
            }, date.year, date.monthValue - 1, date.dayOfMonth).show()
        }
    }
    alert(titleResource = R.string.simulated_reading) {
        customView { form.root }
        okButton {
            val start = form.editStart.text.toString().toIntOrNull() ?: 0
            val daily = form.editNum.text.toString().toIntOrNull() ?: book.totalChapterNum
            if (ReadBook.book === book) saveSimulation(book, start, daily, date, form.srEnabled.isChecked)
        }
        cancelButton()
    }
}
