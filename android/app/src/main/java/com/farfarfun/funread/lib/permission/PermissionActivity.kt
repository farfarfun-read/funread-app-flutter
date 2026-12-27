package com.farfarfun.funread.lib.permission

import android.Manifest.permission
import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.PowerManager
import android.os.ResultReceiver
import android.provider.Settings
import androidx.activity.addCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.IntentCompat
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.appCtx
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.utils.requireSystemService
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

private const val RECEIVER = "permissionResult"
private const val STARTED = 1
private const val FINISHED = 2
private val prompts = Mutex()

private fun granted(name: String) = when (name) {
    permission.MANAGE_EXTERNAL_STORAGE -> Build.VERSION.SDK_INT >= 30 && Environment.isExternalStorageManager()
    permission.POST_NOTIFICATIONS -> NotificationManagerCompat.from(appCtx).areNotificationsEnabled()
    permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS ->
        appCtx.requireSystemService<PowerManager>().isIgnoringBatteryOptimizations(appCtx.packageName)
    else -> appCtx.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED
}

internal fun LifecycleOwner.requestStorage(
    rationale: Int = R.string.tip_perm_request_storage, denied: () -> Unit = {}, allowed: () -> Unit
) = requestAccess(
    if (Build.VERSION.SDK_INT >= 30) arrayOf(permission.MANAGE_EXTERNAL_STORAGE)
    else arrayOf(permission.READ_EXTERNAL_STORAGE, permission.WRITE_EXTERNAL_STORAGE),
    rationale, denied, allowed
)

internal fun LifecycleOwner.requestAccess(
    permissions: Array<String>, rationale: Int, denied: () -> Unit = {}, allowed: () -> Unit = {}
) {
    lifecycleScope.launch(Dispatchers.Main) {
        val ok = try {
            prompts.withLock {
                val missing = permissions.filterNot(::granted)
                if (missing.isEmpty()) return@withLock true
                val opened = CompletableDeferred<Unit>()
                val finished = CompletableDeferred<Unit>()
                val result = object : ResultReceiver(null) {
                    override fun onReceiveResult(code: Int, data: Bundle?) {
                        if (code == STARTED) opened.complete(Unit) else finished.complete(Unit)
                    }
                }
                appCtx.startActivity<PermissionActivity> {
                    putExtra(RECEIVER, result)
                    putExtra(PermissionActivity.KEY_INPUT_PERMISSIONS, missing.toTypedArray())
                    putExtra(PermissionActivity.KEY_RATIONALE, appCtx.getString(rationale))
                }
                // Android can silently block a launch from a background service.
                if (withTimeoutOrNull(5000) { opened.await() } != null) finished.await()
                permissions.all(::granted)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            AppLog.put("请求权限出错", e, true)
            false
        }
        try {
            if (ok) allowed() else denied()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            AppLog.put("处理权限结果出错", e, true)
        }
    }
}

class PermissionActivity : AppCompatActivity() {
    companion object {
        const val KEY_RATIONALE = "KEY_RATIONALE"
        const val KEY_INPUT_PERMISSIONS = "KEY_INPUT_PERMISSIONS"
    }

    private val result by lazy { IntentCompat.getParcelableExtra(intent, RECEIVER, ResultReceiver::class.java) }
    private val permissions: Array<String> by lazy { intent.getStringArrayExtra(KEY_INPUT_PERMISSIONS) ?: emptyArray() }
    private val packageUri get() = Uri.fromParts("package", packageName, null)
    private var waiting = false
    private val settings = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { finish() }
    private val battery = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        request { settings.launch(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri)) }
    }
    private val runtime = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { grants ->
        if (grants.values.all { it }) finish() else request {
            if (permission.POST_NOTIFICATIONS in permissions) notifications()
            else settings.launch(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri))
        }
    }

    @SuppressLint("BatteryLife")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        result?.send(STARTED, null)
        onBackPressedDispatcher.addCallback(this) { }
        waiting = savedInstanceState?.getBoolean("waiting") == true
        if (waiting) return
        val rationale = intent.getStringExtra(KEY_RATIONALE)
        if (permissions.isEmpty() || rationale.isNullOrEmpty()) return finish()
        readerConfirmation(R.string.dialog_title, rationale, R.string.dialog_setting, R.string.dialog_cancel) { yes ->
            if (yes != true) finish() else request {
                waiting = true
                when {
                    Build.VERSION.SDK_INT >= 30 && permission.MANAGE_EXTERNAL_STORAGE in permissions ->
                        settings.launch(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, packageUri))
                    permission.POST_NOTIFICATIONS in permissions && Build.VERSION.SDK_INT < 33 -> notifications()
                    permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS in permissions -> {
                        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri)
                        val name = "com.android.settings.fuelgauge.RequestIgnoreBatteryOptimizations"
                        val matches = packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
                        if (matches.any { it.activityInfo.name == name } &&
                            intent.resolveActivity(packageManager)?.className != name) {
                            battery.launch(intent.setClassName("com.android.settings", name))
                        } else settings.launch(intent)
                    }
                    else -> runtime.launch(permissions)
                }
            }
        }
    }

    private fun notifications() {
        if (Build.VERSION.SDK_INT >= 26) {
            settings.launch(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, applicationInfo.uid))
        } else settings.launch(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri))
    }

    private fun request(action: () -> Unit) {
        try {
            action()
        } catch (e: Exception) {
            AppLog.put("请求权限出错", e, true)
            toastOnUi(R.string.tip_cannot_jump_setting_page)
            finish()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean("waiting", waiting)
        super.onSaveInstanceState(outState)
    }

    override fun onDestroy() {
        if (isFinishing) result?.send(FINISHED, null)
        super.onDestroy()
    }

    override fun finish() {
        super.finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }
}
