package com.farfarfun.funread.service

import android.annotation.SuppressLint
import android.content.SharedPreferences
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.receiver.NetworkChangedListener
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.api.WebSession
import com.farfarfun.funread.help.config.AppConfig
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.servicePendingIntent
import com.farfarfun.funread.utils.startForegroundServiceCompat
import com.farfarfun.funread.utils.startService
import com.farfarfun.funread.utils.stopService
import com.farfarfun.funread.utils.toastOnUi
import splitties.init.appCtx
import splitties.systemservices.powerManager
import splitties.systemservices.wifiManager
import java.io.IOException

class WebService : BaseService(), SharedPreferences.OnSharedPreferenceChangeListener {

    companion object {
        var isRun = false
            private set
        var hostAddress = ""
            private set

        fun start(context: Context) {
            context.startService<WebService>()
        }

        fun startForeground(context: Context) {
            val intent = Intent(context, WebService::class.java)
            context.startForegroundServiceCompat(intent)
        }

        fun stop(context: Context) {
            context.stopService<WebService>()
        }
    }

    private val session = WebSession()
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var notificationList = listOf(appCtx.getString(R.string.service_starting))
    private val networkChangedListener = NetworkChangedListener(this)

    override fun onCreate() {
        super.onCreate()
        defaultSharedPreferences.registerOnSharedPreferenceChangeListener(this)
        networkChangedListener.onNetworkChanged = {
            lifecycleScope.launch { publishAddresses() }
        }
        networkChangedListener.onNetworkLost = networkChangedListener.onNetworkChanged
        networkChangedListener.register()
    }

    override fun onSharedPreferenceChanged(prefs: SharedPreferences?, key: String?) {
        if (session.port == null) return
        when (key) {
            PreferKey.webPort -> upWebServer()
            PreferKey.webServiceWakeLock -> updateLocks()
        }
    }

    @SuppressLint("WakelockTimeout")
    @Suppress("DEPRECATION")
    private fun updateLocks() {
        if (session.port != null && getPrefBoolean(PreferKey.webServiceWakeLock, false)) {
            if (wakeLock == null) {
                wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "funread:WebService")
                wifiLock = wifiManager?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "funread:WebService")
            }
            wakeLock?.let { if (!it.isHeld) it.acquire() }
            wifiLock?.let { if (!it.isHeld) it.acquire() }
        } else {
            wakeLock?.let { if (it.isHeld) it.release() }
            wifiLock?.let { if (it.isHeld) it.release() }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val result = super.onStartCommand(intent, flags, startId)
        when (intent?.action) {
            IntentAction.stop -> stopSelf()
            "copyHostAddress" -> {
                if (hostAddress.isNotEmpty()) sendToClip(hostAddress)
                if (session.port == null) stopSelf()
            }
            else -> upWebServer()
        }
        return result
    }

    override fun onDestroy() {
        defaultSharedPreferences.unregisterOnSharedPreferenceChangeListener(this)
        networkChangedListener.onNetworkChanged = null
        networkChangedListener.onNetworkLost = null
        networkChangedListener.unRegister()
        closeSession()
        super.onDestroy()
    }

    private fun closeSession() {
        session.stop()
        updateLocks()
        hostAddress = ""
        isRun = false
        postEvent(EventBus.WEB_SERVICE, "")
        upTile(false)
    }

    private fun upWebServer() {
        val addresses = NetworkUtils.getLocalIPAddress()
        try {
            if (addresses.isEmpty()) throw IOException(getString(R.string.network_connection_unavailable))
            session.start(AppConfig.webPort)
            updateLocks()
            isRun = true
            upTile(true)
            publishAddresses(addresses)
        } catch (e: IOException) {
            closeSession()
            toastOnUi(e.localizedMessage.orEmpty())
            e.printOnDebug()
            stopSelf()
        }
    }

    private fun publishAddresses(addresses: List<java.net.InetAddress> = NetworkUtils.getLocalIPAddress()) {
        val port = session.port ?: return
        val urls = addresses.map { getString(R.string.http_ip, it.hostAddress, port) }
        hostAddress = urls.firstOrNull().orEmpty()
        notificationList = urls.ifEmpty { listOf(getString(R.string.network_connection_unavailable)) }
        startForegroundNotification()
        postEvent(EventBus.WEB_SERVICE, hostAddress)
    }

    /**
     * 更新通知
     */
    override fun startForegroundNotification() {
        val builder = NotificationCompat.Builder(this, AppConst.channelIdWeb)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSmallIcon(R.drawable.ic_web_service_noti)
            .setOngoing(true)
            .setContentTitle(getString(R.string.web_service))
            .setContentText(notificationList.joinToString("\n"))
            .setContentIntent(
                servicePendingIntent<WebService>("copyHostAddress")
            )
        builder.addAction(
            R.drawable.ic_stop_black_24dp,
            getString(R.string.cancel),
            servicePendingIntent<WebService>(IntentAction.stop)
        )
        val notification = builder.build()
        startDataSyncForeground(NotificationId.WebService, notification)
    }

    @SuppressLint("ObsoleteSdkInt")
    private fun upTile(active: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            kotlin.runCatching {
                startService<WebTileService> {
                    action = if (active) {
                        IntentAction.start
                    } else {
                        IntentAction.stop
                    }
                }
            }

        }
    }
}
