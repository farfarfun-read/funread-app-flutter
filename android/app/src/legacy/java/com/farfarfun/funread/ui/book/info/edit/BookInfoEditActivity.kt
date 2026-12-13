package com.farfarfun.funread.ui.book.info.edit

import android.os.Bundle
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ActivityBookInfoEditBinding
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

class BookInfoEditActivity : BookInfoEditHost<ActivityBookInfoEditBinding>() {
    override val binding by viewBinding(ActivityBookInfoEditBinding::inflate)

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        super.onActivityCreated(savedInstanceState)
        binding.tvChangeCover.setOnClickListener { changeCover() }
        binding.tvSelectCover.setOnClickListener { selectImage() }
        binding.tvRefreshCover.setOnClickListener {
            viewModel.book?.customCoverUrl = binding.tieCoverUrl.text?.toString()
            upCover()
        }
    }

    override fun upView(book: Book) = binding.run {
        tieBookName.setText(book.name)
        tieBookAuthor.setText(book.author)
        spType.setSelection(
            when {
                book.isImage -> 2
                book.isAudio -> 1
                else -> 0
            }
        )
        tieCoverUrl.setText(book.getDisplayCover())
        tieBookIntro.setText(book.getDisplayIntro())
        upCover()
    }

    private fun upCover() {
        viewModel.book?.let {
            binding.ivCover.load(it.getDisplayCover(), it.name, it.author, false, it.origin)
        }
    }

    override fun saveData() = binding.run {
        save(tieBookName.text?.toString().orEmpty(), tieBookAuthor.text?.toString().orEmpty(),
            spType.selectedItemPosition, tieCoverUrl.text?.toString().orEmpty(),
            tieBookIntro.text?.toString().orEmpty())
    }

    override fun coverChangeTo(coverUrl: String) {
        viewModel.book?.customCoverUrl = coverUrl
        binding.tieCoverUrl.setText(coverUrl)
        upCover()
    }
}
