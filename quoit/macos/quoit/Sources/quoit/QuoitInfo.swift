import Foundation

/// App and device facts shared by the iOS and macOS plugins (kept identical in both packages).
enum QuoitInfo {
  /// An https link with a host, at most 500 characters, without user info or whitespace (ADR-0014
  /// build links); nil for anything else.
  static func openableURL(_ value: Any?) -> URL? {
    guard let text = value as? String, text.count <= 500,
      text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
      let url = URL(string: text), url.scheme == "https",
      let host = url.host, !host.isEmpty, url.user == nil
    else { return nil }
    return url
  }

  static func appInfo() -> [String: String] {
    let info = Bundle.main.infoDictionary ?? [:]
    return [
      "appId": Bundle.main.bundleIdentifier ?? "unknown",
      "version": info["CFBundleShortVersionString"] as? String ?? "0",
      "buildNumber": info["CFBundleVersion"] as? String ?? "0",
    ]
  }

  /// Hardware identifier, e.g. "iPhone17,1" or "Mac15,6".
  static func machineModel() -> String {
    #if os(macOS)
      var size = 0
      sysctlbyname("hw.model", nil, &size, nil, 0)
      var buffer = [CChar](repeating: 0, count: max(size, 1))
      sysctlbyname("hw.model", &buffer, &size, nil, 0)
      return String(cString: buffer)
    #else
      var system = utsname()
      uname(&system)
      return withUnsafeBytes(of: &system.machine) { raw in
        String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
      }
    #endif
  }

  /// Application Support/<bundle id>/bugloop, excluded from iCloud and device backups: pending
  /// reports must never leave the device except by upload. The bundle id keeps apps apart on
  /// unsandboxed macOS, where Application Support is shared by every app of the user (otherwise
  /// one app would read and upload another app's reports).
  static func supportDirectory() throws -> String {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let app = Bundle.main.bundleIdentifier ?? "unknown-app"
    var dir = base
      .appendingPathComponent(app, isDirectory: true)
      // Keeps the codename: queued reports and the install id already live there (ADR-0018 phase C).
      .appendingPathComponent("bugloop", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try dir.setResourceValues(values)
    return dir.path
  }
}
