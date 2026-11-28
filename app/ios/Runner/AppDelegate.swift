import AVFoundation
import AudioToolbox
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Required by background_downloader (and local notifications) on iOS 10+ so
    // background transfer notification delegate callbacks route through
    // FlutterAppDelegate. Background URLSession wakeups
    // (`application(_:handleEventsForBackgroundURLSession:completionHandler:)`)
    // are forwarded automatically by FlutterAppDelegate's plugin lifecycle
    // delegate to background_downloader's BDPlugin registered via
    // GeneratedPluginRegistrant below.
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BleProximityPlugin") {
      BleProximityPlugin.register(with: registrar)
    }
    if let motionRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "MountainMotionPlugin") {
      MountainMotionPlugin.register(with: motionRegistrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SosAlarmPlugin") {
      SosAlarmPlugin.register(with: registrar)
    }
  }
}

/// Wave F D4: looping SOS alarm while the incoming-SOS page is open.
/// Plays despite the silent switch (`.playback`), at media volume, only while
/// the app is in the foreground. A locked iPhone rings via the notification
/// sound instead (28 s, `sos_alarm.caf`).
final class SosAlarmPlugin: NSObject, FlutterPlugin {
  private var player: AVAudioPlayer?
  private var vibrationTimer: Timer?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ro.hiiko.app/sos_alarm",
      binaryMessenger: registrar.messenger()
    )
    let instance = SosAlarmPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      result(start())
    case "stop":
      stop()
      result(nil)
    case "setLockScreen", "requestDismissKeyguard":
      result(nil)
    case "canUseFullScreenIntent":
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() -> Bool {
    if player != nil { return true }
    guard let url = Bundle.main.url(forResource: "sos_alarm", withExtension: "caf") else {
      return false
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
      let p = try AVAudioPlayer(contentsOf: url)
      p.numberOfLoops = -1
      p.prepareToPlay()
      p.play()
      player = p
    } catch {
      NSLog("SosAlarm start failed: \(error)")
      return false
    }
    AudioServicesPlayAlertSound(SystemSoundID(kSystemSoundID_Vibrate))
    vibrationTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
      AudioServicesPlayAlertSound(SystemSoundID(kSystemSoundID_Vibrate))
    }
    return true
  }

  private func stop() {
    vibrationTimer?.invalidate()
    vibrationTimer = nil
    player?.stop()
    player = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
