package ro.hiiko.app

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import org.maplibre.android.MapLibre

class MainActivity : FlutterActivity() {
    private var sosPlayer: MediaPlayer? = null
    private var sosVibrator: Vibrator? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Wave F D4: over the lock screen only when launched by an incoming SOS.
        applySosLockScreen(isSosNotificationIntent(intent))

        // MapLibre suppresses every online-file-source request when its
        // ConnectivityReceiver reports no network -- including requests to our
        // loopback tile proxy. Every style routes through that proxy, so this
        // must stay pinned `true` or the proxy becomes unreachable the moment
        // the radio drops.
        //
        // Accepted consequence: a permanent pin means MapLibre never sees the
        // false->true edge networkIsReachableAgain() needs, so it never
        // retries a Connection-failed tile on its own. Recovery is
        // user-initiated -- a pan or zoom issues fresh requests at new
        // coordinates. Driving that edge deliberately was tried on a device
        // and does not work: MapLibre re-schedules nothing.
        MapLibre.getInstance(applicationContext)
        MapLibre.setConnected(true)
    }

    // Dart's TLS stack (BoringSSL in dart:io) reads only the system CA store
    // on Android and ignores network_security_config, so a user-installed CA
    // never reaches it and self-hosted instances behind a private root CA fail
    // TLS (#1255). This hands the user CAs' DER bytes to Dart at startup,
    // where user_ca_trust.dart adds them to SecurityContext.defaultContext.
    // Only `user:` aliases are read because system CAs are already trusted.
    // Failures return an empty list because a missing CA must never stop the
    // app from starting.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine.plugins.add(BleProximityPlugin())
        flutterEngine.plugins.add(MountainMotionPlugin())

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, USER_CA_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getUserCaCertificates") {
                    result.success(readUserCaCertificates())
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SOS_ALARM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> result.success(startSosAlarm())
                    "stop" -> {
                        stopSosAlarm()
                        result.success(null)
                    }
                    "setLockScreen" -> {
                        applySosLockScreen(call.argument<Boolean>("show") == true)
                        result.success(null)
                    }
                    "requestDismissKeyguard" -> {
                        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                        keyguard.requestDismissKeyguard(this, null)
                        result.success(null)
                    }
                    "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        // Before super: the plugin forwards the tap to Dart in super, and the
        // page must already be allowed over the lock screen.
        if (isSosNotificationIntent(intent)) applySosLockScreen(true)
        super.onNewIntent(intent)
    }

    override fun onDestroy() {
        stopSosAlarm()
        super.onDestroy()
    }

    /** A tap, full-screen launch or "Du-mă la el" on the incoming-SOS notification. */
    private fun isSosNotificationIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        val action = intent.action
        if (action != "SELECT_NOTIFICATION" && action != "SELECT_FOREGROUND_NOTIFICATION") {
            return false
        }
        val payload = intent.getStringExtra("payload") ?: return false
        if (!payload.contains("\"type\":\"sos\"")) return false
        return intent.getStringExtra("actionId") != "sos_seen"
    }

    private fun applySosLockScreen(show: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(show)
            setTurnScreenOn(show)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (show) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    private fun startSosAlarm(): Boolean {
        if (sosPlayer != null) return true
        return try {
            val afd = resources.openRawResourceFd(R.raw.sos_alarm)
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            afd.close()
            player.isLooping = true
            player.prepare()
            player.start()
            sosPlayer = player
            startSosVibration()
            true
        } catch (e: Exception) {
            Log.w("SosAlarm", "start failed", e)
            stopSosAlarm()
            false
        }
    }

    private fun startSosVibration() {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (!vibrator.hasVibrator()) return
        val effect = VibrationEffect.createWaveform(longArrayOf(0, 800, 400, 800, 400), 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(
                effect,
                VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM)
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(
                effect,
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            )
        }
        sosVibrator = vibrator
    }

    private fun stopSosAlarm() {
        sosPlayer?.let {
            try {
                it.stop()
            } catch (_: IllegalStateException) {
            }
            it.release()
        }
        sosPlayer = null
        sosVibrator?.cancel()
        sosVibrator = null
    }

    private fun canUseFullScreenIntent(): Boolean {
        if (Build.VERSION.SDK_INT < 34) return true
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.canUseFullScreenIntent()
    }

    private fun readUserCaCertificates(): List<ByteArray> {
        return try {
            val keyStore = KeyStore.getInstance("AndroidCAStore")
            keyStore.load(null)
            keyStore.aliases().toList()
                .filter { it.startsWith("user:") }
                // One unreadable certificate is dropped instead of emptying
                // the whole list.
                .mapNotNull { alias ->
                    runCatching { keyStore.getCertificate(alias)?.encoded }.getOrNull()
                }
        } catch (e: Exception) {
            Log.w(TAG, "Could not read user CA certificates", e)
            emptyList()
        }
    }

    companion object {
        private const val USER_CA_CHANNEL = "ro.hiiko.app/user_ca"
        private const val SOS_ALARM_CHANNEL = "ro.hiiko.app/sos_alarm"
        private const val TAG = "UserCaTrust"
    }
}
