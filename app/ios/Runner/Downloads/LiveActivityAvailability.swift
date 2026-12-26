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

  /// Whether `plugIns` (the app's `PlugIns` folder) holds the extension.
  static func extensionPresent(in plugIns: URL?) -> Bool {
    guard let plugIns = plugIns else { return false }
    return FileManager.default.fileExists(
      atPath: plugIns.appendingPathComponent("GolpoDownloadsActivity.appex").path)
  }
}
