import AppIntents
import Foundation

// The buttons of the download Live Activity on iOS 17 and later (add-search-and-downloads task
// 3.31). ActivityKit runs a `LiveActivityIntent` in the app's own process, the widget extension
// only draws the button: each `perform` hands one `DownloadActivityCommand` to the hub, which
// reaches Dart over the `golpo/live_activity` channel. An id that is not well formed is refused
// here and again in Dart. Cancel and Play open the app (Cancel opens the app's own confirmation,
// it never cancels by itself); Pause and Resume do not.

@available(iOS 17.0, *)
struct PauseDownloadIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Pause download"
  static var isDiscoverable: Bool { false }

  @Parameter(title: "Download") var entryId: String

  init() { entryId = "" }
  init(entryId: String) { self.entryId = entryId }

  func perform() async throws -> some IntentResult {
    DownloadActivityIntentSupport.submit(.pause, entryId)
    return .result()
  }
}

@available(iOS 17.0, *)
struct ResumeDownloadIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Resume download"
  static var isDiscoverable: Bool { false }

  @Parameter(title: "Download") var entryId: String

  init() { entryId = "" }
  init(entryId: String) { self.entryId = entryId }

  func perform() async throws -> some IntentResult {
    DownloadActivityIntentSupport.submit(.resume, entryId)
    return .result()
  }
}

/// Opens the app, which asks "Cancel <title>?". Nothing is cancelled before the user confirms there.
@available(iOS 17.0, *)
struct CancelDownloadIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Cancel download"
  static var isDiscoverable: Bool { false }
  static var openAppWhenRun: Bool { true }

  @Parameter(title: "Download") var entryId: String

  init() { entryId = "" }
  init(entryId: String) { self.entryId = entryId }

  func perform() async throws -> some IntentResult {
    DownloadActivityIntentSupport.submit(.confirmCancel, entryId)
    return .result()
  }
}

/// Starts playing the finished book; opens the app, as playback needs it in front.
@available(iOS 17.0, *)
struct PlayDownloadIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Play download"
  static var isDiscoverable: Bool { false }
  static var openAppWhenRun: Bool { true }

  @Parameter(title: "Download") var entryId: String

  init() { entryId = "" }
  init(entryId: String) { self.entryId = entryId }

  func perform() async throws -> some IntentResult {
    DownloadActivityIntentSupport.submit(.play, entryId)
    return .result()
  }
}

enum DownloadActivityIntentSupport {
  /// Nothing is sent for an id that is not well formed.
  static func submit(_ kind: DownloadActivityCommand.Kind, _ entryId: String) {
    guard let command = DownloadActivityCommand(kind: kind, entryId: entryId) else { return }
    DownloadActivityCommandHub.shared.submit(command)
  }
}
