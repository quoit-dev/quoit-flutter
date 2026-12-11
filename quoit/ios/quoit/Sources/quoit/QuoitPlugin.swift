import CoreMotion
import Flutter
import UIKit

/// Quoit native layer (ADR-0006). Registration does no work: nothing runs until Dart calls a
/// method or subscribes to shakes, which the SDK only does after the first frame.
public class QuoitPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let motion = CMMotionManager()
  private var detector: ShakeDetector?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = QuoitPlugin()
    let methods = FlutterMethodChannel(
      name: "dev.quoit/platform", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)
    let shakes = FlutterEventChannel(name: "dev.quoit/shake", binaryMessenger: registrar.messenger())
    shakes.setStreamHandler(instance)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "appInfo":
      result(QuoitInfo.appInfo())
    case "deviceInfo":
      result(["model": QuoitInfo.machineModel(), "osVersion": "iOS \(UIDevice.current.systemVersion)"])
    case "installerId":
      installerId { result($0) }
    case "openUrl":
      guard let url = QuoitInfo.openableURL((call.arguments as? [String: Any])?["url"]) else {
        return result(false)
      }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    case "supportDirectory":
      do { result(try QuoitInfo.supportDirectory()) } catch {
        // Error type only: messages can carry paths or device data.
        result(FlutterError(code: "native_error", message: String(describing: type(of: error)), details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// "testflight", "app_store" or "simulator"; Dart maps it to an install source.
  ///
  /// Uses the receipt path (deprecated by Apple but working) rather than StoreKit's
  /// AppTransaction, because fetching an uncached AppTransaction can show an App Store sign-in
  /// prompt, and an SDK must never show system UI in its host app (ADR-0006).
  private func installerId(_ done: @escaping (String?) -> Void) {
    #if targetEnvironment(simulator)
      done("simulator")
    #else
      guard let path = Bundle.main.appStoreReceiptURL?.path else { return done(nil) }
      done(path.contains("sandboxReceipt") ? "testflight" : "app_store")
    #endif
  }

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    guard motion.isAccelerometerAvailable else { return nil }
    let args = arguments as? [String: Any]
    let threshold = min(max((args?["thresholdG"] as? Double) ?? 2.7, 1.5), 6.0)
    let peaks = min(max((args?["requiredPeaks"] as? Int) ?? 2, 1), 6)
    let detector = ShakeDetector(thresholdG: threshold, requiredPeaks: peaks)
    self.detector = detector
    motion.accelerometerUpdateInterval = 1.0 / 30.0
    motion.startAccelerometerUpdates(to: .main) { data, _ in
      guard let a = data?.acceleration else { return }
      // CoreMotion reports in g already.
      if detector.onSample(x: a.x, y: a.y, z: a.z, timestampMs: Int64(Date().timeIntervalSince1970 * 1000)) {
        events(nil)
      }
    }
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    motion.stopAccelerometerUpdates()
    detector = nil
    return nil
  }
}
