import Foundation

/// Whether the download Live Activity can be shown. In every case but
/// `available` nothing is asked of ActivityKit and downloads go on as before;
/// the Downloads tab is then the only progress surface.
enum LiveActivityAvailability {
  case available
  /// A signing tool removed the extension from the app (open edition,
  /// `add-open-distribution` task 3.7).
  case extensionMissing
  /// The user turned Live Activities off for Golpo, or this device has none.
  case disabled

  static func decide(extensionPresent: Bool, activitiesEnabled: Bool) -> LiveActivityAvailability {
    if !extensionPresent { return .extensionMissing }
    return activitiesEnabled ? .available : .disabled
  }

  /// Whether `plugIns` (the app's `PlugIns` folder) holds the extension: its bundle with an
  /// `Info.plist`, so an empty folder left behind by a tool does not count.
  static func extensionPresent(in plugIns: URL?) -> Bool {
    guard let plugIns = plugIns else { return false }
    let info = plugIns.appendingPathComponent("GolpoDownloadsActivity.appex")
      .appendingPathComponent("Info.plist")
    return FileManager.default.fileExists(atPath: info.path)
  }
}

extension LiveActivityAvailability {
  /// The word the `golpo/live_activity` channel answers `availability` with.
  /// A missing extension is "unsupported": the app can do nothing about it.
  var wire: String {
    switch self {
    case .available: return "available"
    case .disabled: return "disabled"
    case .extensionMissing: return "unsupported"
    }
  }
}
