package ro.hiiko.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.TriggerEvent
import android.hardware.TriggerEventListener
import android.hardware.display.DisplayManager
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.view.Display
import android.view.Surface
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Hardware motion & battery telemetry plugin for Adaptive Mountain
 * Battery Saver ("Stationary Sleep") and the Wave F step counter (DF-1).
 *
 * Uses `Sensor.TYPE_STEP_COUNTER` (batched 2s FIFO, needs `ACTIVITY_RECOGNITION`
 * on API 29+) when granted, plus `Sensor.TYPE_ACCELEROMETER` (batched 5s FIFO)
 * while moving and `Sensor.TYPE_SIGNIFICANT_MOTION` (0.08 mW DSP wake-up
 * trigger) while asleep as the permissionless fallback. Since Wave F it also
 * sends the attitude (`TYPE_ROTATION_VECTOR`, true north) for the compass and
 * barometric altitude (`TYPE_PRESSURE`); neither needs a permission.
 */
class MountainMotionPlugin :
    FlutterPlugin,
    ActivityAware,
    PluginRegistry.RequestPermissionsResultListener,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    SensorEventListener {

    private var appContext: Context? = null
    private var sensorManager: SensorManager? = null
    private var accelSensor: Sensor? = null
    private var significantMotionSensor: Sensor? = null
    private var stepCounterSensor: Sensor? = null
    private var stepRegistered = false
    private var stepBaseline = -1L
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    /** Own listener object: `unregisterListener(this)` (accelerometer) must
     *  never stop the step counter (Correction 10). */
    private val stepListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event?.sensor?.type != Sensor.TYPE_STEP_COUNTER || event.values.isEmpty()) return
            val raw = event.values[0].toLong()
            if (stepBaseline < 0) stepBaseline = raw
            val total = (raw - stepBaseline).coerceAtLeast(0L)
            // event.timestamp is elapsedRealtimeNanos of the (batched) sample.
            val ageMs = (SystemClock.elapsedRealtimeNanos() - event.timestamp) / 1_000_000L
            val t = System.currentTimeMillis() - ageMs.coerceAtLeast(0L)
            emitOnMain(mapOf("kind" to "steps", "total" to total, "t" to t))
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var accelRegistered = false
    private var accelBatched = false
    private var sigMotionArmed = false
    private var wakeSentinelMode = false
    private var persistentKeepScreenOn = false
    private var turnWakeKeepOnActive = false
    private var turnWakeLock: PowerManager.WakeLock? = null
    private var turnWakeReleaseRunnable: Runnable? = null

    private val linearMagWindow = DoubleArray(WINDOW_CAPACITY)
    private var windowCount = 0
    private var windowWriteIdx = 0
    private var gravityEst = SensorManager.GRAVITY_EARTH.toDouble()
    private var lastSampleEmitElapsedMs = 0L
    private var consecutiveImpactSamples = 0

    // ---- Wave F A6 (rot) / A8 (baro). Own listener objects: unregisterAccelSafe
    // calls unregisterListener(this), which must never drop these sensors. ----
    private var rotationSensor: Sensor? = null
    private var pressureSensor: Sensor? = null
    private var sensorThread: HandlerThread? = null
    private var sensorHandler: Handler? = null
    @Volatile private var rotRegistered = false
    @Volatile private var baroRegistered = false
    @Volatile private var rotPeriodMs = 50L
    private var lastRotEmitElapsedMs = 0L
    // Android normally reports the status right after registration; MEDIUM
    // (20°) is the neutral assumption until it does.
    @Volatile private var rotStatus = SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM
    private var declinationRad = 0.0
    private var declinationKnown = false
    private var declinationCheckedElapsedMs = 0L
    private var displayRotationDeg = 0
    private var displayCheckedElapsedMs = 0L
    private val rotQuat = FloatArray(4)
    private val rotRaw = FloatArray(9)
    private var baroRefHpa = Float.NaN
    private val baroWarmup = ArrayList<Float>(3)
    private var lastBaroEventNs = 0L

    private val attitudeListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event == null || event.values.size < 4) return
            val nowElapsed = SystemClock.elapsedRealtime()
            if (nowElapsed - lastRotEmitElapsedMs < rotPeriodMs - 5) return
            lastRotEmitElapsedMs = nowElapsed
            val sinceDecl = nowElapsed - declinationCheckedElapsedMs
            if ((!declinationKnown && sinceDecl > DECLINATION_RETRY_MS) ||
                sinceDecl > DECLINATION_REFRESH_MS
            ) {
                refreshDeclination(nowElapsed)
            }
            if (nowElapsed - displayCheckedElapsedMs > DISPLAY_CHECK_MS) {
                refreshDisplayRotation(nowElapsed)
            }
            // Only the 4 quaternion components: some vendors reject 5-value input.
            for (i in 0..3) rotQuat[i] = event.values[i]
            SensorManager.getRotationMatrixFromVector(rotRaw, rotQuat)
            // R is device→world with Y = magnetic north; rotate about Z by the
            // declination so Y = true north (contract C-3).
            val c = cos(declinationRad)
            val s = sin(declinationRad)
            val m = ArrayList<Double>(9)
            for (j in 0..2) m.add(c * rotRaw[j] + s * rotRaw[3 + j])
            for (j in 0..2) m.add(-s * rotRaw[j] + c * rotRaw[3 + j])
            for (j in 0..2) m.add(rotRaw[6 + j].toDouble())
            emitOnMain(
                mapOf(
                    "kind" to "rot",
                    "m" to m,
                    "accuracyDeg" to rotationAccuracyDeg(event),
                    "disp" to displayRotationDeg,
                    "t" to wallClockMs(event.timestamp),
                ),
            )
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
            rotStatus = accuracy
        }
    }

    private val baroListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event == null || event.values.isEmpty()) return
            val hpa = event.values[0]
            // Outside 300–1100 hPa (≈ +9 km .. −700 m) is a sensor glitch.
            if (!hpa.isFinite() || hpa < 300f || hpa > 1100f) return
            if (lastBaroEventNs != 0L && event.timestamp - lastBaroEventNs < BARO_MIN_INTERVAL_NS) return
            lastBaroEventNs = event.timestamp
            if (baroRefHpa.isNaN()) {
                // Reference = median of the first 3 samples (the first one after
                // registration is often stale on some vendors).
                baroWarmup.add(hpa)
                if (baroWarmup.size < 3) return
                baroWarmup.sort()
                baroRefHpa = baroWarmup[1]
                baroWarmup.clear()
            }
            val p0 = SensorManager.PRESSURE_STANDARD_ATMOSPHERE
            val relM = SensorManager.getAltitude(p0, hpa) - SensorManager.getAltitude(p0, baroRefHpa)
            emitOnMain(
                mapOf(
                    "kind" to "baro",
                    "relM" to relM.toDouble(),
                    "t" to wallClockMs(event.timestamp),
                ),
            )
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private val significantTriggerListener = object : TriggerEventListener() {
        override fun onTrigger(event: TriggerEvent?) {
            sigMotionArmed = false
            emitOnMain(
                mapOf(
                    "kind" to "step_wake",
                    "stepBandVariance" to 1.5,
                    "isMovingHardware" to true,
                ),
            )
            // Transition back to batched step-variance monitoring after wake.
            startStepMonitoringInternal()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val ctx = binding.applicationContext
        appContext = ctx
        val sm = ctx.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        sensorManager = sm
        accelSensor = sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        significantMotionSensor = sm?.getDefaultSensor(Sensor.TYPE_SIGNIFICANT_MOTION)
        stepCounterSensor = sm?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        rotationSensor = sm?.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        pressureSensor = sm?.getDefaultSensor(Sensor.TYPE_PRESSURE)

        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CHANNEL).also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopAllInternal()
        stopAttitudeInternal()
        stopBarometerInternal()
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        eventSink = null
        sensorManager = null
        appContext = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        // Last Dart listener gone: nobody can receive rot/baro, stop them.
        stopAttitudeInternal()
        stopBarometerInternal()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
        if (persistentKeepScreenOn) {
            val act = binding.activity
            act.runOnUiThread {
                runCatching {
                    act.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
            }
        }
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        val detaching = activity
        val hadFlag = persistentKeepScreenOn || turnWakeKeepOnActive
        turnWakeKeepOnActive = false
        cancelTurnWakeRunnableOnly()
        releaseTurnWakeLockOnly()
        if (hadFlag && detaching != null) {
            detaching.runOnUiThread {
                runCatching {
                    detaching.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
            }
        }
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != STEP_PERMISSION_REQUEST_CODE) return false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (permissions.isNotEmpty()) {
            setStepPermissionRequested(!granted)
        }
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
        return true
    }

    private fun hasStepPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        val ctx = appContext ?: return false
        return ctx.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun wasStepPermissionRequested(): Boolean {
        val ctx = appContext ?: return false
        return ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_STEP_PERM_REQUESTED, false)
    }

    private fun setStepPermissionRequested(requested: Boolean) {
        val ctx = appContext ?: return
        ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_STEP_PERM_REQUESTED, requested)
            .apply()
    }

    private fun canRequestStepPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        if (hasStepPermission()) return false
        val act = activity ?: return false
        if (!wasStepPermissionRequested()) return true
        return act.shouldShowRequestPermissionRationale(Manifest.permission.ACTIVITY_RECOGNITION)
    }

    private fun requestStepPermission(result: MethodChannel.Result) {
        if (hasStepPermission()) {
            result.success(true)
            return
        }
        val act = activity
        if (act == null || pendingPermissionResult != null ||
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
        ) {
            result.success(false)
            return
        }
        pendingPermissionResult = result
        act.requestPermissions(
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            STEP_PERMISSION_REQUEST_CODE,
        )
    }

    /** Registers TYPE_STEP_COUNTER once; first event is a synthetic total 0. */
    private fun ensureStepCounterRegistered() {
        if (stepRegistered || !hasStepPermission()) return
        val sm = sensorManager ?: return
        val sensor = stepCounterSensor ?: return
        stepBaseline = -1L
        stepRegistered = sm.registerListener(
            stepListener,
            sensor,
            SensorManager.SENSOR_DELAY_NORMAL,
            STEP_REPORT_LATENCY_US,
        )
        if (stepRegistered) {
            emitOnMain(mapOf("kind" to "steps", "total" to 0L, "t" to System.currentTimeMillis()))
        }
    }

    private fun stopStepCounter() {
        if (stepRegistered) {
            runCatching { sensorManager?.unregisterListener(stepListener) }
            stepRegistered = false
        }
        stepBaseline = -1L
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startStepMonitoring" -> {
                val ok = startStepMonitoringInternal()
                result.success(ok)
            }
            "armStationaryWakeTrigger" -> {
                val ok = armStationaryWakeInternal()
                result.success(ok)
            }
            "stop" -> {
                stopAllInternal()
                result.success(true)
            }
            "getBatterySnapshot" -> {
                result.success(readBatterySnapshot())
            }
            "getBatteryHealthStatus" -> {
                result.success(readBatteryHealthStatus())
            }
            "requestIgnoreBatteryOptimizations" -> {
                result.success(requestIgnoreBatteryOptimizationsInternal())
            }
            "hasStepPermission" -> result.success(hasStepPermission())
            "canRequestStepPermission" -> result.success(canRequestStepPermission())
            "requestStepPermission" -> requestStepPermission(result)
            "startAttitude" -> {
                val periodMs = call.argument<Int>("periodMs") ?: 50
                result.success(startAttitudeInternal(periodMs))
            }
            "stopAttitude" -> {
                stopAttitudeInternal()
                result.success(true)
            }
            "startBarometer" -> result.success(startBarometerInternal())
            "stopBarometer" -> {
                stopBarometerInternal()
                result.success(true)
            }
            "setScreenKeepOn" -> {
                val keepOn = call.argument<Boolean>("keepOn") == true
                setScreenKeepOnInternal(keepOn, result)
            }
            "pulseWakeScreenForTurn" -> {
                val durationMs = call.argument<Number>("durationMs")?.toLong()
                    ?: TURN_WAKE_DEFAULT_MS
                pulseWakeScreenForTurnInternal(durationMs, result)
            }
            else -> result.notImplemented()
        }
    }

    private fun startStepMonitoringInternal(): Boolean {
        ensureStepCounterRegistered()
        val sm = sensorManager ?: return false
        cancelSignificantMotionSafe(sm)
        wakeSentinelMode = false
        resetWindow()
        val accel = accelSensor ?: return false
        if (accelRegistered && !accelBatched) {
            unregisterAccelSafe(sm)
        }
        if (!accelRegistered) {
            accelRegistered = sm.registerListener(
                this,
                accel,
                SensorManager.SENSOR_DELAY_NORMAL,
                BATCH_REPORT_LATENCY_US,
            )
            accelBatched = accelRegistered
        }
        return accelRegistered
    }

    private fun armStationaryWakeInternal(): Boolean {
        ensureStepCounterRegistered()
        val sm = sensorManager ?: return false
        val sig = significantMotionSensor
        if (sig != null) {
            // Unregister continuous accelerometer so AP CPU can enter deep suspend;
            // DSP wake-up sensor triggers significantTriggerListener on walking motion.
            unregisterAccelSafe(sm)
            if (!sigMotionArmed) {
                sigMotionArmed = sm.requestTriggerSensor(significantTriggerListener, sig)
            }
            if (sigMotionArmed) {
                return true
            }
        }
        // Fallback for rare devices without TYPE_SIGNIFICANT_MOTION: keep low-rate
        // accelerometer in instant-wake sentinel mode.
        wakeSentinelMode = true
        consecutiveImpactSamples = 0
        val accel = accelSensor ?: return false
        if (!accelRegistered) {
            accelRegistered = sm.registerListener(
                this,
                accel,
                SensorManager.SENSOR_DELAY_NORMAL,
            )
            accelBatched = false
        }
        return accelRegistered
    }

    private fun stopAllInternal() {
        val sm = sensorManager
        if (sm != null) {
            unregisterAccelSafe(sm)
            cancelSignificantMotionSafe(sm)
        }
        stopStepCounter()
        clearScreenWakeStateInternal()
        wakeSentinelMode = false
        resetWindow()
    }

    private fun setScreenKeepOnInternal(keepOn: Boolean, result: MethodChannel.Result) {
        cancelTurnWakeRunnableOnly()
        releaseTurnWakeLockOnly()
        turnWakeKeepOnActive = false
        persistentKeepScreenOn = keepOn
        val act = activity
        if (act == null) {
            result.success(false)
            return
        }
        act.runOnUiThread {
            val ok = runCatching {
                if (keepOn) {
                    act.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    act.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                true
            }.getOrDefault(false)
            result.success(ok)
        }
    }

    private fun pulseWakeScreenForTurnInternal(
        durationMs: Long,
        result: MethodChannel.Result,
    ) {
        val clampedMs = durationMs.coerceIn(TURN_WAKE_MIN_MS, TURN_WAKE_MAX_MS)
        cancelTurnWakeRunnableOnly()
        val ctx = activity ?: appContext
        val pm = ctx?.getSystemService(Context.POWER_SERVICE) as? PowerManager
        var wokeWithLock = false
        if (pm != null && !pm.isInteractive) {
            wokeWithLock = acquireTurnWakeLock(pm, clampedMs)
        } else {
            releaseTurnWakeLockOnly()
        }

        val act = activity
        if (act == null) {
            if (wokeWithLock) {
                scheduleTurnWakeRelease(clampedMs)
                result.success(true)
            } else {
                result.success(false)
            }
            return
        }

        act.runOnUiThread {
            val flagApplied = runCatching {
                act.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                true
            }.getOrDefault(false)
            if (flagApplied || wokeWithLock) {
                if (flagApplied) turnWakeKeepOnActive = true
                scheduleTurnWakeRelease(clampedMs)
            }
            result.success(flagApplied || wokeWithLock)
        }
    }

    @Suppress("DEPRECATION")
    private fun acquireTurnWakeLock(pm: PowerManager, durationMs: Long): Boolean {
        releaseTurnWakeLockOnly()
        return runCatching {
            val flags = PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                PowerManager.ACQUIRE_CAUSES_WAKEUP
            val wl = pm.newWakeLock(flags, TURN_WAKE_LOCK_TAG).apply {
                setReferenceCounted(false)
                acquire(durationMs)
            }
            turnWakeLock = wl
            true
        }.getOrDefault(false)
    }

    private fun scheduleTurnWakeRelease(delayMs: Long) {
        cancelTurnWakeRunnableOnly()
        val runnable = Runnable {
            turnWakeReleaseRunnable = null
            releaseTurnWakePulseInternal()
        }
        turnWakeReleaseRunnable = runnable
        mainHandler.postDelayed(runnable, delayMs)
    }

    private fun releaseTurnWakePulseInternal() {
        cancelTurnWakeRunnableOnly()
        releaseTurnWakeLockOnly()
        if (turnWakeKeepOnActive) {
            turnWakeKeepOnActive = false
            if (!persistentKeepScreenOn) {
                val act = activity
                act?.runOnUiThread {
                    runCatching {
                        act.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
            }
        }
    }

    private fun clearScreenWakeStateInternal() {
        val hadFlag = persistentKeepScreenOn || turnWakeKeepOnActive
        persistentKeepScreenOn = false
        turnWakeKeepOnActive = false
        cancelTurnWakeRunnableOnly()
        releaseTurnWakeLockOnly()
        if (hadFlag) {
            val act = activity
            act?.runOnUiThread {
                runCatching {
                    act.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
            }
        }
    }

    private fun cancelTurnWakeRunnableOnly() {
        turnWakeReleaseRunnable?.let { mainHandler.removeCallbacks(it) }
        turnWakeReleaseRunnable = null
    }

    private fun releaseTurnWakeLockOnly() {
        val wl = turnWakeLock ?: return
        turnWakeLock = null
        runCatching {
            if (wl.isHeld) wl.release()
        }
    }

    private fun unregisterAccelSafe(sm: SensorManager) {
        if (accelRegistered) {
            runCatching { sm.unregisterListener(this) }
            accelRegistered = false
        }
        accelBatched = false
    }

    private fun cancelSignificantMotionSafe(sm: SensorManager) {
        val sig = significantMotionSensor
        if (sigMotionArmed && sig != null) {
            runCatching { sm.cancelTriggerSensor(significantTriggerListener, sig) }
        }
        sigMotionArmed = false
    }

    private fun resetWindow() {
        windowCount = 0
        windowWriteIdx = 0
        consecutiveImpactSamples = 0
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_ACCELEROMETER || event.values.size < 3) return
        val ax = event.values[0].toDouble()
        val ay = event.values[1].toDouble()
        val az = event.values[2].toDouble()
        val mag = sqrt(ax * ax + ay * ay + az * az)

        // Low-pass gravity filter + high-pass footstep linear acceleration residual.
        gravityEst = 0.9 * gravityEst + 0.1 * mag
        val linear = mag - gravityEst

        if (wakeSentinelMode) {
            if (kotlin.math.abs(linear) >= FOOTSTEP_WAKE_ACCEL_MPS2) {
                consecutiveImpactSamples++
                if (consecutiveImpactSamples >= 2) {
                    wakeSentinelMode = false
                    consecutiveImpactSamples = 0
                    emitOnMain(
                        mapOf(
                            "kind" to "step_wake",
                            "stepBandVariance" to (linear * linear),
                            "isMovingHardware" to true,
                        ),
                    )
                    // Transition back to batched step-variance monitoring after wake,
                    // matching significantTriggerListener.
                    startStepMonitoringInternal()
                }
            } else {
                consecutiveImpactSamples = 0
            }
            return
        }

        linearMagWindow[windowWriteIdx] = linear
        windowWriteIdx = (windowWriteIdx + 1) % WINDOW_CAPACITY
        if (windowCount < WINDOW_CAPACITY) windowCount++

        val nowElapsed = SystemClock.elapsedRealtime()
        if (windowCount >= 10 && nowElapsed - lastSampleEmitElapsedMs >= SAMPLE_EMIT_INTERVAL_MS) {
            lastSampleEmitElapsedMs = nowElapsed
            val variance = computeVariance()
            val moving = variance >= MOVING_VARIANCE_THRESHOLD
            emitOnMain(
                mapOf(
                    "kind" to "motion_sample",
                    "stepBandVariance" to variance,
                    "isMovingHardware" to moving,
                ),
            )
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun computeVariance(): Double {
        val n = windowCount
        if (n <= 1) return 0.0
        var sum = 0.0
        for (i in 0 until n) sum += linearMagWindow[i]
        val mean = sum / n
        var sq = 0.0
        for (i in 0 until n) {
            val d = linearMagWindow[i] - mean
            sq += d * d
        }
        return sq / n
    }

    private fun readBatterySnapshot(): Map<String, Any> {
        val ctx = appContext
        val bm = ctx?.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val pm = ctx?.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val pct = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            ?.takeIf { it in 0..100 } ?: 100
        val lowPower = pm?.isPowerSaveMode == true
        return mapOf(
            "batteryPercent" to pct,
            "osLowPowerMode" to lowPower,
        )
    }

    private fun readBatteryHealthStatus(): Map<String, Any> {
        val ctx = appContext
        val bm = ctx?.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val pm = ctx?.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val pct = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            ?.takeIf { it in 0..100 } ?: 100
        val isCharging = bm?.isCharging == true
        val isPowerSaveMode = pm?.isPowerSaveMode == true
        val isIgnoring = if (ctx != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            pm?.isIgnoringBatteryOptimizations(ctx.packageName) ?: true
        } else {
            true
        }
        return mapOf(
            "batteryLevel" to pct,
            "isCharging" to isCharging,
            "isPowerSaveMode" to isPowerSaveMode,
            "isIgnoringBatteryOptimizations" to isIgnoring,
        )
    }

    private fun requestIgnoreBatteryOptimizationsInternal(): Boolean {
        val ctx = activity ?: appContext ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (pm?.isIgnoringBatteryOptimizations(ctx.packageName) == true) {
            return true
        }
        val pkgUri = Uri.fromParts("package", ctx.packageName, null)
        val candidates = listOf(
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply { data = pkgUri },
        )
        for (intent in candidates) {
            if (activity == null) {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val launched = runCatching {
                ctx.startActivity(intent)
                true
            }.getOrDefault(false)
            if (launched) return true
        }
        return false
    }

    private fun emitOnMain(payload: Map<String, Any>) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            eventSink?.success(payload)
        } else {
            mainHandler.post { eventSink?.success(payload) }
        }
    }

    private fun ensureSensorHandler(): Handler {
        sensorHandler?.let { return it }
        val thread = HandlerThread("MountainSensors").also { it.start() }
        sensorThread = thread
        return Handler(thread.looper).also { sensorHandler = it }
    }

    private fun releaseSensorThreadIfIdle() {
        if (rotRegistered || baroRegistered) return
        sensorThread?.quitSafely()
        sensorThread = null
        sensorHandler = null
    }

    private fun startAttitudeInternal(periodMs: Int): Boolean {
        val sm = sensorManager ?: return false
        val sensor = rotationSensor ?: return false
        rotPeriodMs = periodMs.coerceIn(20, 1000).toLong()
        if (rotRegistered) return true
        val now = SystemClock.elapsedRealtime()
        declinationKnown = false
        refreshDeclination(now)
        refreshDisplayRotation(now)
        lastRotEmitElapsedMs = 0L
        rotRegistered = sm.registerListener(
            attitudeListener,
            sensor,
            (rotPeriodMs * 1000L).toInt(),
            ensureSensorHandler(),
        )
        if (!rotRegistered) releaseSensorThreadIfIdle()
        return rotRegistered
    }

    private fun stopAttitudeInternal() {
        val sm = sensorManager
        if (rotRegistered && sm != null) {
            runCatching { sm.unregisterListener(attitudeListener) }
        }
        rotRegistered = false
        releaseSensorThreadIfIdle()
    }

    private fun startBarometerInternal(): Boolean {
        val sm = sensorManager ?: return false
        val sensor = pressureSensor ?: return false
        if (baroRegistered) return true
        baroRefHpa = Float.NaN
        baroWarmup.clear()
        lastBaroEventNs = 0L
        // 1 Hz with up to 5 s batching: the sensor hub buffers, the CPU wakes
        // ~every 5 s instead of every second.
        baroRegistered = sm.registerListener(
            baroListener,
            sensor,
            BARO_SAMPLING_US,
            BARO_MAX_LATENCY_US,
            ensureSensorHandler(),
        )
        if (!baroRegistered) releaseSensorThreadIfIdle()
        return baroRegistered
    }

    private fun stopBarometerInternal() {
        val sm = sensorManager
        if (baroRegistered && sm != null) {
            runCatching { sm.unregisterListener(baroListener) }
        }
        baroRegistered = false
        releaseSensorThreadIfIdle()
    }

    /** Degrees; −1 = unknown. values[4] = estimated heading accuracy (rad, API 18+). */
    private fun rotationAccuracyDeg(event: SensorEvent): Double {
        val v4 = if (event.values.size > 4) event.values[4] else -1f
        val fromVector =
            if (v4.isFinite() && v4 > 0f) Math.toDegrees(v4.toDouble()) else -1.0
        val fromStatus = when (rotStatus) {
            SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> 10.0
            SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> 20.0
            SensorManager.SENSOR_STATUS_ACCURACY_LOW -> 45.0
            SensorManager.SENSOR_STATUS_UNRELIABLE -> 60.0
            else -> -1.0 // SENSOR_STATUS_NO_CONTACT
        }
        var acc = when {
            fromVector >= 0.0 && fromStatus >= 45.0 -> max(fromVector, fromStatus)
            fromVector >= 0.0 -> fromVector
            else -> fromStatus
        }
        if (!declinationKnown && acc >= 0.0) acc = max(acc, UNKNOWN_DECLINATION_MIN_ACC_DEG)
        return acc
    }

    private fun refreshDeclination(nowElapsed: Long) {
        declinationCheckedElapsedMs = nowElapsed
        val ctx = appContext ?: return
        val fine = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) return
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        var best: Location? = null
        try {
            for (provider in lm.getProviders(true)) {
                val loc = lm.getLastKnownLocation(provider) ?: continue
                if (best == null || loc.time > best.time) best = loc
            }
        } catch (_: SecurityException) {
            return
        } catch (_: IllegalArgumentException) {
            return
        }
        val loc = best ?: return
        val alt = if (loc.hasAltitude()) loc.altitude.toFloat() else 0f
        val d = GeomagneticField(
            loc.latitude.toFloat(),
            loc.longitude.toFloat(),
            alt,
            System.currentTimeMillis(),
        ).declination
        if (!d.isFinite()) return
        declinationRad = Math.toRadians(d.toDouble())
        declinationKnown = true
    }

    private fun refreshDisplayRotation(nowElapsed: Long) {
        displayCheckedElapsedMs = nowElapsed
        val dm = appContext?.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        val rotation = dm?.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0
        displayRotationDeg = when (rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
    }

    /** SensorEvent.timestamp is elapsedRealtimeNanos; contract C-3 wants epoch ms. */
    private fun wallClockMs(eventTimestampNs: Long): Long =
        System.currentTimeMillis() -
            (SystemClock.elapsedRealtimeNanos() - eventTimestampNs) / 1_000_000L

    companion object {
        private const val METHOD_CHANNEL = "ro.hiiko.app/mountain_motion"
        private const val EVENT_CHANNEL = "ro.hiiko.app/mountain_motion/events"
        private const val BATCH_REPORT_LATENCY_US = 5_000_000 // 5s hardware sensor FIFO batch
        private const val SAMPLE_EMIT_INTERVAL_MS = 4_000L
        private const val WINDOW_CAPACITY = 25 // ~5s at SENSOR_DELAY_NORMAL (~5 Hz)
        private const val MOVING_VARIANCE_THRESHOLD = 0.035 // m^2/s^4
        private const val FOOTSTEP_WAKE_ACCEL_MPS2 = 1.15 // m/s^2
        private const val DECLINATION_RETRY_MS = 60_000L // no last fix yet: retry every minute
        private const val DECLINATION_REFRESH_MS = 600_000L // declination changes < 0.1°/10 km
        private const val DISPLAY_CHECK_MS = 500L
        private const val UNKNOWN_DECLINATION_MIN_ACC_DEG = 15.0 // Romania ≈ +6°, Europe up to ±10°
        private const val BARO_SAMPLING_US = 1_000_000
        private const val BARO_MAX_LATENCY_US = 5_000_000
        private const val BARO_MIN_INTERVAL_NS = 900_000_000L // ≤ 1 event/s to Dart
        private const val STEP_REPORT_LATENCY_US = 2_000_000 // 2 s FIFO: the step rule needs fresh counts
        private const val STEP_PERMISSION_REQUEST_CODE = 0x5717
        private const val PREFS_NAME = "mountain_motion_prefs"
        private const val KEY_STEP_PERM_REQUESTED = "step_permission_requested"
        private const val TURN_WAKE_LOCK_TAG = "hiiko:turn_wake"
        private const val TURN_WAKE_MIN_MS = 3_000L
        private const val TURN_WAKE_MAX_MS = 18_000L
        private const val TURN_WAKE_DEFAULT_MS = 15_000L
    }
}
