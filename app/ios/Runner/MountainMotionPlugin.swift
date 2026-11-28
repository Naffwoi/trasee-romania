import CoreLocation
import CoreMotion
import Flutter
import UIKit

/// Hardware CoreMotion (`CMMotionActivityManager`) + battery/Low-Power-Mode bridge
/// for hiiko's 4-State Mountain Power Engine.
///
/// Uses `NSMotionUsageDescription` already declared in `Info.plist`. On iOS,
/// `CMMotionActivityManager` runs on the M-series motion coprocessor (< 0.2 mW)
/// and delivers immediate walking/running/cycling wake callbacks while the app
/// holds its low-power 3km CoreLocation background assertion.
public final class MountainMotionPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private static let methodChannelName = "ro.hiiko.app/mountain_motion"
  private static let eventChannelName = "ro.hiiko.app/mountain_motion/events"

  private let activityManager = CMMotionActivityManager()
  private let pedometer = CMPedometer()
  private var pedometerRunning = false
  private let motionQueue: OperationQueue = {
    let q = OperationQueue()
    q.name = "ro.hiiko.app.mountain_motion"
    q.maxConcurrentOperationCount = 1
    q.qualityOfService = .utility
    return q
  }()

  private var eventSink: FlutterEventSink?
  private var monitoring = false
  private var armedForWake = false
  private var persistentKeepScreenOn = false
  private var turnWakeWorkItem: DispatchWorkItem?

  // ---- Wave F A6 (rot) / A8 (baro) ----
  private let attitudeManager = CMMotionManager()
  private let altimeter = CMAltimeter()
  private var headingManager: CLLocationManager?
  private let sensorQueue: OperationQueue = {
    let q = OperationQueue()
    q.name = "ro.hiiko.app.mountain_sensors"
    q.maxConcurrentOperationCount = 1
    q.qualityOfService = .userInitiated
    return q
  }()
  // Main thread only:
  private var attitudeRunning = false
  private var attitudeFrame: CMAttitudeReferenceFrame = .xTrueNorthZVertical
  private var headingAccuracyDeg: Double = -1
  private var headingAccuracyAt = Date.distantPast
  private var declinationRad: Double = 0
  private var declinationKnown = false
  private var baroRunning = false
  // sensorQueue only:
  private var votesRefToDevice = 0
  private var votesDeviceToRef = 0
  private var lastBaroTimestamp: TimeInterval = 0

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = MountainMotionPlugin()
    let methodChannel = FlutterMethodChannel(
      name: methodChannelName,
      binaryMessenger: registrar.messenger()
    )
    let eventChannel = FlutterEventChannel(
      name: eventChannelName,
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)
    eventChannel.setStreamHandler(instance)
    UIDevice.current.isBatteryMonitoringEnabled = true
  }

  public func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    stopAttitude()
    stopBarometer()
    return nil
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startStepMonitoring":
      ensurePedometerStarted()
      armedForWake = false
      let ok = ensureActivityUpdatesStarted()
      result(ok)

    case "armStationaryWakeTrigger":
      ensurePedometerStarted()
      armedForWake = true
      let ok = ensureActivityUpdatesStarted()
      result(ok)

    case "stop":
      stopInternal()
      result(true)

    case "getBatterySnapshot":
      result(readBatterySnapshot())

    case "getBatteryHealthStatus":
      result(readBatteryHealthStatus())

    case "requestIgnoreBatteryOptimizations":
      result(false)

    case "hasStepPermission":
      result(CMPedometer.isStepCountingAvailable() &&
             CMPedometer.authorizationStatus() == .authorized)

    case "canRequestStepPermission":
      result(CMPedometer.isStepCountingAvailable() &&
             CMPedometer.authorizationStatus() == .notDetermined)

    case "requestStepPermission":
      requestStepPermission(result)

    case "startAttitude":
      let args = call.arguments as? [String: Any]
      let periodMs = (args?["periodMs"] as? Int) ?? 50
      result(startAttitude(periodMs: periodMs))

    case "stopAttitude":
      stopAttitude()
      result(true)

    case "startBarometer":
      result(startBarometer())

    case "stopBarometer":
      stopBarometer()
      result(true)

    case "setScreenKeepOn":
      let args = call.arguments as? [String: Any]
      let keepOn = (args?["keepOn"] as? Bool) ?? false
      setScreenKeepOn(keepOn, result: result)

    case "pulseWakeScreenForTurn":
      let args = call.arguments as? [String: Any]
      let durationMs = (args?["durationMs"] as? NSNumber)?.intValue ?? 15_000
      pulseWakeScreenForTurn(durationMs: durationMs, result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func ensureActivityUpdatesStarted() -> Bool {
    guard CMMotionActivityManager.isActivityAvailable() else {
      return false
    }
    if monitoring {
      return true
    }
    monitoring = true
    activityManager.startActivityUpdates(to: motionQueue) { [weak self] activity in
      guard let self = self, let activity = activity else { return }
      let activeLocomotion = activity.walking || activity.running || activity.cycling
      let stationary = activity.stationary && !activeLocomotion
      if self.armedForWake && activeLocomotion && activity.confidence != .low {
        self.armedForWake = false
        self.emitOnMain([
          "kind": "step_wake",
          "stepBandVariance": 1.5,
          "isMovingHardware": true,
        ])
        return
      }
      self.emitOnMain([
        "kind": "motion_sample",
        "stepBandVariance": stationary ? 0.002 : (activeLocomotion ? 0.85 : 0.08),
        "isMovingHardware": !stationary,
      ])
    }
    return true
  }

  /// A one-off query is what shows the Motion & Fitness prompt.
  private func requestStepPermission(_ result: @escaping FlutterResult) {
    guard CMPedometer.isStepCountingAvailable() else {
      result(false)
      return
    }
    switch CMPedometer.authorizationStatus() {
    case .authorized:
      result(true)
    case .notDetermined:
      let now = Date()
      pedometer.queryPedometerData(from: now.addingTimeInterval(-60), to: now) { _, _ in
        DispatchQueue.main.async {
          result(CMPedometer.authorizationStatus() == .authorized)
        }
      }
    default:
      result(false) // denied / restricted: only Settings can change it
    }
  }

  /// Starts live step counting. Only when authorized, so the synthetic
  /// `total: 0` is never sent for a counter that will never count.
  private func ensurePedometerStarted() {
    guard !pedometerRunning,
          CMPedometer.isStepCountingAvailable(),
          CMPedometer.authorizationStatus() == .authorized else { return }
    pedometerRunning = true
    let start = Date()
    emitOnMain([
      "kind": "steps",
      "total": 0,
      "t": Int64(start.timeIntervalSince1970 * 1000),
    ])
    pedometer.startUpdates(from: start) { [weak self] data, error in
      guard let self = self, error == nil, let data = data else { return }
      self.emitOnMain([
        "kind": "steps",
        "total": data.numberOfSteps.intValue,
        "t": Int64(data.endDate.timeIntervalSince1970 * 1000),
      ])
    }
  }

  deinit {
    turnWakeWorkItem?.cancel()
  }

  private func stopInternal() {
    if pedometerRunning {
      pedometer.stopUpdates()
      pedometerRunning = false
    }
    if monitoring {
      activityManager.stopActivityUpdates()
      monitoring = false
    }
    armedForWake = false
    resetScreenWakeOnMain()
  }

  // MARK: Screen wake (J4-1)

  private func setScreenKeepOn(_ keepOn: Bool, result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(false)
        return
      }
      self.cancelTurnWakePulse()
      self.persistentKeepScreenOn = keepOn
      UIApplication.shared.isIdleTimerDisabled = keepOn
      result(true)
    }
  }

  private func pulseWakeScreenForTurn(durationMs: Int, result: @escaping FlutterResult) {
    let clampedMs = min(18_000, max(3_000, durationMs))
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(false)
        return
      }
      guard UIApplication.shared.applicationState == .active else {
        result(false)
        return
      }
      self.cancelTurnWakePulse()
      UIApplication.shared.isIdleTimerDisabled = true
      let item = DispatchWorkItem { [weak self] in
        guard let self = self else { return }
        self.turnWakeWorkItem = nil
        UIApplication.shared.isIdleTimerDisabled = self.persistentKeepScreenOn
      }
      self.turnWakeWorkItem = item
      DispatchQueue.main.asyncAfter(
        deadline: .now() + .milliseconds(clampedMs),
        execute: item
      )
      result(true)
    }
  }

  private func cancelTurnWakePulse() {
    turnWakeWorkItem?.cancel()
    turnWakeWorkItem = nil
  }

  private func resetScreenWakeOnMain() {
    let resetBlock = { [weak self] in
      guard let self = self else { return }
      self.cancelTurnWakePulse()
      self.persistentKeepScreenOn = false
      UIApplication.shared.isIdleTimerDisabled = false
    }
    if Thread.isMainThread {
      resetBlock()
    } else {
      DispatchQueue.main.async(execute: resetBlock)
    }
  }

  // MARK: Attitude (A6)

  private func startAttitude(periodMs: Int) -> Bool {
    guard attitudeManager.isDeviceMotionAvailable else { return false }
    let frames = CMMotionManager.availableAttitudeReferenceFrames()
    let frame: CMAttitudeReferenceFrame
    if frames.contains(.xTrueNorthZVertical) {
      frame = .xTrueNorthZVertical
    } else if frames.contains(.xMagneticNorthZVertical) {
      frame = .xMagneticNorthZVertical
    } else {
      return false
    }
    attitudeManager.deviceMotionUpdateInterval = Double(min(1000, max(20, periodMs))) / 1000.0
    attitudeManager.showsDeviceMovementDisplay = false
    if attitudeRunning { return true }
    attitudeRunning = true
    restartAttitude(with: frame)
    startHeadingAccuracy()
    return true
  }

  private func restartAttitude(with frame: CMAttitudeReferenceFrame) {
    guard attitudeRunning else { return }
    attitudeManager.stopDeviceMotionUpdates()
    attitudeFrame = frame
    attitudeManager.startDeviceMotionUpdates(using: frame, to: sensorQueue) { [weak self] motion, error in
      self?.handleMotion(motion, error)
    }
  }

  private func stopAttitude() {
    attitudeRunning = false
    attitudeManager.stopDeviceMotionUpdates()
    headingManager?.stopUpdatingHeading()
  }

  /// Runs on sensorQueue.
  private func handleMotion(_ motion: CMDeviceMotion?, _ error: Error?) {
    if let nsError = error as NSError? {
      if nsError.domain == CMErrorDomain,
         nsError.code == Int(CMErrorTrueNorthNotAvailable.rawValue) {
        DispatchQueue.main.async { [weak self] in
          guard let self = self, self.attitudeFrame == .xTrueNorthZVertical,
                CMMotionManager.availableAttitudeReferenceFrames().contains(.xMagneticNorthZVertical)
          else { return }
          self.restartAttitude(with: .xMagneticNorthZVertical)
        }
      }
      return
    }
    guard let motion = motion else { return }
    let r = motion.attitude.rotationMatrix
    voteConvention(r, motion.gravity)
    // Reference frame: X = north, Y = west, Z = up. World (C-3): X = east, Y = north, Z = up.
    var m: [Double]
    if votesDeviceToRef > votesRefToDevice {
      // R maps device → reference: device axis j in reference = column j of R.
      m = [-r.m21, -r.m22, -r.m23, r.m11, r.m12, r.m13, r.m31, r.m32, r.m33]
    } else {
      // R maps reference → device (default): device axis j in reference = row j of R.
      m = [-r.m12, -r.m22, -r.m32, r.m11, r.m21, r.m31, r.m13, r.m23, r.m33]
    }
    let calibrationDeg: Double
    switch motion.magneticField.accuracy {
    case .high: calibrationDeg = 10
    case .medium: calibrationDeg = 20
    case .low: calibrationDeg = 45
    default: calibrationDeg = 60 // uncalibrated
    }
    let t = wallMs(motion.timestamp)
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.attitudeRunning, let sink = self.eventSink else { return }
      let magnetic = self.attitudeFrame == .xMagneticNorthZVertical
      if magnetic && self.declinationKnown {
        let c = cos(self.declinationRad)
        let s = sin(self.declinationRad)
        let row0 = [m[0], m[1], m[2]]
        let row1 = [m[3], m[4], m[5]]
        for j in 0..<3 {
          m[j] = c * row0[j] + s * row1[j]
          m[3 + j] = -s * row0[j] + c * row1[j]
        }
      }
      let headingFresh = Date().timeIntervalSince(self.headingAccuracyAt) < 5 && self.headingAccuracyDeg >= 0
      var acc = headingFresh ? self.headingAccuracyDeg : calibrationDeg
      if magnetic && !self.declinationKnown { acc = max(acc, 15) }
      sink([
        "kind": "rot",
        "m": m,
        "accuracyDeg": acc,
        "disp": self.currentDisplayRotationDeg(),
        "t": t,
      ])
    }
  }

  /// Runs on sensorQueue. Gravity (device frame) tells which way R maps.
  private func voteConvention(_ r: CMRotationMatrix, _ g: CMAcceleration) {
    guard votesRefToDevice + votesDeviceToRef < 50 else { return }
    let decisive = abs(r.m13 - r.m31) + abs(r.m23 - r.m32)
    guard decisive > 0.3 else { return }
    let errRefToDevice = abs(g.x + r.m13) + abs(g.y + r.m23)
    let errDeviceToRef = abs(g.x + r.m31) + abs(g.y + r.m32)
    if errRefToDevice <= errDeviceToRef { votesRefToDevice += 1 } else { votesDeviceToRef += 1 }
  }

  private func startHeadingAccuracy() {
    guard CLLocationManager.headingAvailable() else { return }
    let lm = headingManager ?? CLLocationManager()
    lm.delegate = self
    lm.headingFilter = 1
    headingManager = lm
    lm.startUpdatingHeading()
  }

  /// Main thread only. Same convention as Android Display.getRotation().
  private func currentDisplayRotationDeg() -> Int {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    switch scene?.interfaceOrientation ?? .portrait {
    case .landscapeRight: return 90 // home button right = device turned counter-clockwise
    case .portraitUpsideDown: return 180
    case .landscapeLeft: return 270
    default: return 0
    }
  }

  /// CMLogItem.timestamp is seconds since boot; contract C-3 wants epoch ms.
  private func wallMs(_ timestamp: TimeInterval) -> Int64 {
    let ageS = ProcessInfo.processInfo.systemUptime - timestamp
    return Int64(((Date().timeIntervalSince1970 - ageS) * 1000).rounded())
  }

  // MARK: Barometer (A8)

  private func startBarometer() -> Bool {
    guard CMAltimeter.isRelativeAltitudeAvailable() else { return false }
    switch CMAltimeter.authorizationStatus() {
    case .denied, .restricted:
      return false
    default:
      break // .notDetermined triggers the Motion prompt (NSMotionUsageDescription)
    }
    if baroRunning { return true }
    baroRunning = true
    sensorQueue.addOperation { [weak self] in self?.lastBaroTimestamp = 0 }
    altimeter.startRelativeAltitudeUpdates(to: sensorQueue) { [weak self] data, error in
      guard let self = self else { return }
      if let nsError = error as NSError? {
        if nsError.domain == CMErrorDomain,
           nsError.code == Int(CMErrorMotionActivityNotAuthorized.rawValue) {
          DispatchQueue.main.async { self.stopBarometer() }
        }
        return
      }
      guard let data = data else { return }
      if data.timestamp - self.lastBaroTimestamp < 0.9 { return }
      self.lastBaroTimestamp = data.timestamp
      let rel = data.relativeAltitude.doubleValue
      let t = self.wallMs(data.timestamp)
      DispatchQueue.main.async {
        guard self.baroRunning, let sink = self.eventSink else { return }
        sink(["kind": "baro", "relM": rel, "t": t])
      }
    }
    return true
  }

  private func stopBarometer() {
    baroRunning = false
    altimeter.stopRelativeAltitudeUpdates()
  }

  private func readBatterySnapshot() -> [String: Any] {
    UIDevice.current.isBatteryMonitoringEnabled = true
    let rawLevel = UIDevice.current.batteryLevel
    let pct = rawLevel >= 0 ? Int((rawLevel * 100.0).rounded()) : 100
    let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    return [
      "batteryPercent": min(100, max(0, pct)),
      "osLowPowerMode": lowPower,
    ]
  }

  private func readBatteryHealthStatus() -> [String: Any] {
    UIDevice.current.isBatteryMonitoringEnabled = true
    let rawLevel = UIDevice.current.batteryLevel
    let pct = rawLevel >= 0 ? Int((rawLevel * 100.0).rounded()) : 100
    let state = UIDevice.current.batteryState
    let isCharging = state == .charging || state == .full
    let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    return [
      "batteryLevel": min(100, max(0, pct)),
      "isCharging": isCharging,
      "isPowerSaveMode": lowPower,
      "isIgnoringBatteryOptimizations": true,
    ]
  }

  private func emitOnMain(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }
}

extension MountainMotionPlugin: CLLocationManagerDelegate {
  public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    headingAccuracyDeg = newHeading.headingAccuracy
    headingAccuracyAt = Date()
    // trueHeading is valid only when this manager also runs location updates
    // (it does not); use it when the system provides it anyway.
    if newHeading.trueHeading >= 0 && newHeading.magneticHeading >= 0 {
      var d = newHeading.trueHeading - newHeading.magneticHeading
      if d > 180 { d -= 360 }
      if d <= -180 { d += 360 }
      declinationRad = d * Double.pi / 180
      declinationKnown = true
    }
  }

  public func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool {
    false // the app shows compass_calibrate_hint itself
  }
}
