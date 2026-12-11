import Cocoa
import FlutterMacOS

/// Quoit native layer for macOS (ADR-0006). Same channels as iOS; Macs have no
/// accelerometer, so the shake stream never emits and the button or `Quoit.show()` is used.
public class QuoitPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = QuoitPlugin()
    let methods = FlutterMethodChannel(name: "dev.quoit/platform", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(instance, channel: methods)
    let shakes = FlutterEventChannel(name: "dev.quoit/shake", binaryMessenger: registrar.messenger)
    shakes.setStreamHandler(instance)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "appInfo":
      result(QuoitInfo.appInfo())
    case "deviceInfo":
      result([
        "model": QuoitInfo.machineModel(),
        "osVersion": "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
      ])
    case "installerId":
      // Mac App Store detection is not needed yet; local and developer builds report nil.
      result(nil)
    case "openUrl":
      guard let url = QuoitInfo.openableURL((call.arguments as? [String: Any])?["url"]) else {
        return result(false)
      }
      result(NSWorkspace.shared.open(url))
    case "supportDirectory":
      do { result(try QuoitInfo.supportDirectory()) } catch {
        result(FlutterError(code: "native_error", message: String(describing: type(of: error)), details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    nil
  }
}
