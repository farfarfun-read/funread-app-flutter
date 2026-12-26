package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.MenuItem
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi

class HttpTtsEditDialog() : HttpTtsForm(),
    Toolbar.OnMenuItemClickListener {

    constructor(id: Long) : this() {
        arguments = Bundle().apply {
            putLong("id", id)
        }
    }

    private val toolbar get() = checkNotNull(requireView().findViewById<Toolbar>(R.id.tool_bar))
    private val viewModel by viewModels<HttpTtsEditViewModel>()

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        super.onFragmentCreated(view, savedInstanceState)
        toolbar.setBackgroundColor(primaryColor)
        viewModel.initData(arguments) {
            if (this.view === view) initView(httpTTS = it)
        }
        initMenu()
    }

    override fun onDestroyView() {
        viewModel.cancelLoad()
        super.onDestroyView()
    }

    private fun initMenu() {
        toolbar.inflateMenu(R.menu.speak_engine_edit)
        toolbar.menu.applyTint(requireContext())
        toolbar.setOnMenuItemClickListener(this)
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        if (!viewModel.ready) return true
        val current = view ?: return true
        when (item?.itemId) {
            R.id.menu_save -> viewModel.save(dataFromView()) {
                if (view === current) toastOnUi("保存成功")
            }
            R.id.menu_login -> dataFromView().let { httpTts ->
                if (httpTts.loginUrl.isNullOrBlank()) {
                    toastOnUi("登录url不能为空")
                } else {
                    viewModel.save(httpTts) {
                        if (view !== current) return@save
                        startActivity<SourceLoginActivity> {
                            putExtra("type", "httpTts")
                            putExtra("key", httpTts.id.toString())
                        }
                    }
                }
            }
            R.id.menu_show_login_header -> alert {
                setTitle(R.string.login_header)
                dataFromView().getLoginHeader()?.let { loginHeader ->
                    setMessage(loginHeader)
                }
            }
            R.id.menu_del_login_header -> dataFromView().removeLoginHeader()
            R.id.menu_copy_source -> dataFromView().let {
                context?.sendToClip(GSON.toJson(it))
            }
            R.id.menu_paste_source -> viewModel.importFromClip {
                if (view === current) initView(it)
            }
            R.id.menu_log -> showDialogFragment<AppLogDialog>()
            R.id.menu_help -> showHelp("httpTTSHelp")
        }
        return true
    }

    private fun dataFromView() = viewModel.draft(formData(viewModel.id))
}
