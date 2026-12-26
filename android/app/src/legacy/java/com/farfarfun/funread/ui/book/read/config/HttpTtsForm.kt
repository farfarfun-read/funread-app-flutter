package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.databinding.DialogHttpTtsEditBinding
import com.farfarfun.funread.ui.widget.code.addJsPattern
import com.farfarfun.funread.ui.widget.code.addJsonPattern
import com.farfarfun.funread.ui.widget.code.addFunReadPattern
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

abstract class HttpTtsForm : BaseDialogFragment(R.layout.dialog_http_tts_edit, true) {
    private val binding by viewBinding(DialogHttpTtsEditBinding::bind)

    protected abstract fun menuAction(id: Int)

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        binding.toolBar.run {
            setBackgroundColor(primaryColor)
            inflateMenu(R.menu.speak_engine_edit)
            menu.applyTint(requireContext())
            setOnMenuItemClickListener { menuAction(it.itemId); true }
        }
        binding.tvUrl.run {
            addFunReadPattern()
            addJsonPattern()
            addJsPattern()
        }
        binding.tvLoginUrl.run {
            addFunReadPattern()
            addJsonPattern()
            addJsPattern()
        }
        binding.tvLoginUi.addJsonPattern()
        binding.tvLoginCheckJs.addJsPattern()
        binding.tvHeaders.run {
            addFunReadPattern()
            addJsonPattern()
            addJsPattern()
        }
    }

    fun initView(httpTTS: HttpTTS) {
        binding.tvName.setText(httpTTS.name)
        binding.tvUrl.setText(httpTTS.url)
        binding.tvContentType.setText(httpTTS.contentType)
        binding.tvConcurrentRate.setText(httpTTS.concurrentRate)
        binding.tvLoginUrl.setText(httpTTS.loginUrl)
        binding.tvLoginUi.setText(httpTTS.loginUi)
        binding.tvLoginCheckJs.setText(httpTTS.loginCheckJs)
        binding.tvHeaders.setText(httpTTS.header)
    }

    protected fun formData(id: Long): HttpTTS {
        return HttpTTS(
            id = id,
            name = binding.tvName.text.toString(),
            url = binding.tvUrl.text.toString(),
            contentType = binding.tvContentType.text?.toString(),
            concurrentRate = binding.tvConcurrentRate.text?.toString(),
            loginUrl = binding.tvLoginUrl.text?.toString(),
            loginUi = binding.tvLoginUi.text?.toString(),
            loginCheckJs = binding.tvLoginCheckJs.text?.toString(),
            header = binding.tvHeaders.text?.toString()
        )
    }

}
