package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import android.annotation.SuppressLint
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.removePref

@SuppressLint("InflateParams")
internal fun OtherConfigFragment.showUserAgentDialog() {
    alert(getString(R.string.user_agent)) {
        val alertBinding = DialogEditTextBinding.inflate(layoutInflater).apply {
            editView.hint = getString(R.string.user_agent)
            editView.setText(AppConfig.userAgent)
        }
        customView { alertBinding.root }
        okButton {
            val userAgent = alertBinding.editView.text?.toString()
            if (userAgent.isNullOrBlank()) {
                removePref(PreferKey.userAgent)
            } else {
                putPrefString(PreferKey.userAgent, userAgent)
            }
        }
        cancelButton()
    }
}

internal fun OtherConfigFragment.alertLocalPassword() {
    context?.alert(R.string.set_local_password, R.string.set_local_password_summary) {
        val editTextBinding = DialogEditTextBinding.inflate(layoutInflater).apply {
            editView.hint = "password"
        }
        customView {
            editTextBinding.root
        }
        okButton {
            LocalConfig.password = editTextBinding.editView.text.toString()
        }
        cancelButton()
    }
}
