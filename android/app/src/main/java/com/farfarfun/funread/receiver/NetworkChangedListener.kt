package com.farfarfun.funread.receiver

import android.annotation.SuppressLint
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network

class NetworkChangedListener(context: Context) {

    var onNetworkLost: (() -> Unit)? = null
    var onNetworkChanged: (() -> Unit)? = null

    // WebService constructs this listener before its base context is attached.
    private val manager by lazy { checkNotNull(context.getSystemService(ConnectivityManager::class.java)) }
    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onLost(network: Network) {
            onNetworkLost?.invoke()
        }

        override fun onAvailable(network: Network) {
            onNetworkChanged?.invoke()
        }
    }

    @SuppressLint("MissingPermission")
    fun register() {
        manager.registerDefaultNetworkCallback(callback)
    }

    fun unRegister() {
        manager.unregisterNetworkCallback(callback)
    }
}
