package com.farfarfun.funread.ui.association

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.previewShelfLink
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class AddToBookshelfDialog() : ShelfLinkPrompt() {

    constructor(bookUrl: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("bookUrl", bookUrl)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    private var request: Job? = null

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    override fun onDismiss(dialog: DialogInterface) {
        request?.cancel()
        super.onDismiss(dialog)
        if (arguments?.getBoolean("finishOnDismiss") == true) {
            activity?.finish()
        }
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        val bookUrl = arguments?.getString("bookUrl")
        if (bookUrl.isNullOrBlank()) {
            toastOnUi("url不能为空")
            dismiss()
            return
        }
        showPrompt()
        updateLoading(true)
        request = viewLifecycleOwner.lifecycleScope.launch {
            try {
                val book = withContext(IO) { previewShelfLink(bookUrl) }
                if (dialog?.isShowing != true) return@launch
                startActivity<BookInfoActivity> {
                    putExtra("name", book.name)
                    putExtra("author", book.author)
                    putExtra("bookUrl", book.bookUrl)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLog.put("添加书籍出错", e)
                toastOnUi(e.localizedMessage.orEmpty())
            }
            dismissAllowingStateLoss()
        }
    }
}
