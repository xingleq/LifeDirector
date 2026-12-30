package app.lifedirector.mobile

import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** The system owns the credential. No PIN or biometric data crosses the channel. */
internal class JournalPrivacy(private val activity: Activity) {
    private val prefs = activity.getSharedPreferences("journal_settings", Activity.MODE_PRIVATE)
    private var waiting: MethodChannel.Result? = null
    private var target: Boolean? = null
    private var signal: CancellationSignal? = null
    private val request = 4822
    private var privatePage = false

    fun updateWindow() {
        val secure = WindowManager.LayoutParams.FLAG_SECURE
        if (privatePage || prefs.getBoolean("lock", false) || prefs.getBoolean("shield", false)) {
            activity.window.addFlags(secure)
        } else {
            activity.window.clearFlags(secure)
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> result.success(prefs.all)
            "unlock" -> authenticate(null, result)
            "lock" -> authenticate(call.arguments as Boolean, result)
            "privatePage" -> {
                privatePage = call.arguments as Boolean
                updateWindow()
                result.success(true)
            }
            "theme", "days", "ideas", "shield", "welcomed" -> {
                val edit = prefs.edit()
                when (call.method) {
                    "theme", "days" -> edit.putInt(call.method, call.arguments as Int)
                    else -> edit.putBoolean(call.method, call.arguments as Boolean)
                }
                val ok = edit.commit()
                updateWindow()
                result.success(ok)
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun authenticate(change: Boolean?, result: MethodChannel.Result) {
        if (waiting != null) return result.error("busy", "请先完成验证", null)
        val manager = activity.getSystemService(KeyguardManager::class.java)
        if (!manager.isDeviceSecure) {
            result.error("setup", "请先在手机设置中启用安全锁屏", null)
            return
        }
        waiting = result
        target = change
        val title = when (change) {
            true -> "开启手记应用锁"
            false -> "关闭手记应用锁"
            null -> "解锁 Life Director 手记"
        }
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val cancel = CancellationSignal()
                signal = cancel
                BiometricPrompt.Builder(activity)
                    .setTitle(title)
                    .setAllowedAuthenticators(Authenticators.BIOMETRIC_STRONG or Authenticators.DEVICE_CREDENTIAL)
                    .build()
                    .authenticate(cancel, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(value: BiometricPrompt.AuthenticationResult) {
                            if (signal === cancel) finish(true)
                        }
                        override fun onAuthenticationError(code: Int, message: CharSequence) {
                            if (signal === cancel) finish(false)
                        }
                    })
            } else {
                val intent = manager.createConfirmDeviceCredentialIntent(title, "请使用手机锁屏凭据")
                if (intent != null) activity.startActivityForResult(intent, request) else finish(false)
            }
        } catch (_: Exception) {
            finish(false)
        }
    }

    fun handleResult(code: Int, value: Int): Boolean {
        if (code != request) return false
        finish(value == Activity.RESULT_OK)
        return true
    }

    private fun finish(success: Boolean) {
        val pending = waiting ?: return
        val change = target
        waiting = null
        signal = null
        target = null
        if (success && change != null) {
            val old = prefs.getBoolean("lock", false)
            if (!prefs.edit().putBoolean("lock", change).commit()) {
                prefs.edit().putBoolean("lock", old).commit()
                pending.error("storage", "设置保存失败", null)
                return
            }
            updateWindow()
        }
        pending.success(success)
    }

    fun close() {
        signal?.cancel()
        finish(false)
    }
}
