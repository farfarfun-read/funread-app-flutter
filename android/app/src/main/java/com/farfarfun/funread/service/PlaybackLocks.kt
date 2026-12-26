package com.farfarfun.funread.service

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.annotation.SuppressLint
import android.net.wifi.WifiManager
import android.os.PowerManager
import androidx.lifecycle.LifecycleService
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.observeSharedPreferences

internal class PlaybackLocks(service: LifecycleService, key: String, tag: String) {
    private val cpu by lazy {
        appCtx.requireSystemService<PowerManager>().newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, tag).apply {
            setReferenceCounted(false)
        }
    }
    private val wifi by lazy {
        @Suppress("DEPRECATION")
        appCtx.getSystemService(WifiManager::class.java)?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, tag)?.apply {
            setReferenceCounted(false)
        }
    }
    private var enabled = service.getPrefBoolean(key)
    private var held = false
    var playing = false
        set(value) {
            field = value
            update()
        }

    init {
        service.observeSharedPreferences { _, changed ->
            if (changed == key || changed == null) {
                enabled = service.getPrefBoolean(key)
                update()
            }
        }
    }

    @SuppressLint("WakelockTimeout")
    private fun update() {
        val acquire = enabled && playing
        if (acquire == held) return
        if (acquire) cpu.acquire() else if (cpu.isHeld) cpu.release()
        held = acquire
        try {
            wifi?.let {
                if (acquire) it.acquire()
                if (!acquire && it.isHeld) it.release()
            }
        } catch (e: SecurityException) {
            AppLog.put("无法调整播放 Wi-Fi 锁", e)
        }
    }
}
