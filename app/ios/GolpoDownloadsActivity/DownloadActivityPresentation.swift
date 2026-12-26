import Foundation

/// A button of the activity.
enum DownloadActivityAction: String, CaseIterable {
  case pause, resume, cancel, play

  var visibleText: String {
    switch self {
    case .pause: return "Pause"
    case .resume: return "Resume"
    case .cancel: return "Cancel"
    case .play: return "Play"
    }
  }

  var systemImage: String {
    switch self {
    case .pause: return "pause.fill"
    case .resume: return "arrow.down.circle.fill"
    case .cancel: return "xmark"
    case .play: return "play.fill"
    }
  }

  var commandKind: DownloadActivityCommand.Kind {
    switch self {
    case .pause: return .pause
    case .resume: return .resume
    case .cancel: return .confirmCancel
    case .play: return .play
    }
  }

  /// Whether pressing it brings the app to the front: Cancel (the app's question) and Play do,
  /// Pause and Resume do not.
  var opensApp: Bool { self == .cancel || self == .play }
}

/// Every decision of the Live Activity that is not drawing (add-search-and-downloads task 3.31):
/// which words, which buttons, in which state, on which iOS version, how long the finished state
/// stays. The views only draw what this says. Foundation only (`make test-ios-rules`).
struct DownloadActivityPresentation {
  let text: DownloadActivityText
  /// The running system's major version (`ProcessInfo.operatingSystemVersion.majorVersion`).
  let osMajorVersion: Int

  init(text: DownloadActivityText, osMajorVersion: Int) {
    self.text = text
    self.osMajorVersion = osMajorVersion
  }

  /// App Intents in a Live Activity start at iOS 17; iOS 16.1 to 16.x draw no buttons and a tap
  /// opens the app at the Downloads tab.
  static let firstVersionWithButtons = 17

  /// How long the finished state stays on the lock screen after the queue empties.
  static let finishedLinger: TimeInterval = 5

  var state: DownloadActivityState { text.state }

  var buttonsAvailable: Bool { osMajorVersion >= Self.firstVersionWithButtons }

  /// The buttons of the expanded presentation and the lock screen, in order. None before iOS 17,
  /// and none without a well-formed entry id (the press could not say which entry it is for). Not
  /// shown while the app asks for attention: tapping opens the app.
  var actions: [DownloadActivityAction] {
    guard buttonsAvailable, state.entryId != nil else { return [] }
    switch state.phase {
    case .downloading: return [.pause, .cancel]
    case .paused: return [.resume, .cancel]
    case .needsAttention: return []
    case .finished: return [.play]
    }
  }

  /// What VoiceOver says for a button: the action and the title ("Pause Dracula").
  func label(for action: DownloadActivityAction) -> String {
    "\(action.visibleText) \(state.title)"
  }

  /// What VoiceOver adds after a button's label.
  func hint(for action: DownloadActivityAction) -> String {
    switch action {
    case .pause: return "Pauses the download"
    case .resume: return "Resumes the download"
    case .cancel: return "Opens Golpo to ask you to confirm"
    case .play: return "Opens Golpo and plays the book"
    }
  }

  /// The command a press sends, for exactly the entry that was drawn. Nil when [action] is not on
  /// offer now.
  func command(for action: DownloadActivityAction) -> DownloadActivityCommand? {
    guard actions.contains(action) else { return nil }
    return DownloadActivityCommand(kind: action.commandKind, entryId: state.entryId)
  }

  /// The hint of the whole activity for VoiceOver: "Actions: Pause Dracula, Cancel Dracula".
  var actionsHint: String? {
    let list = actions.map(label(for:))
    return list.isEmpty ? nil : "Actions: " + list.joined(separator: ", ")
  }

  /// The compact presentation's trailing percent, next to the ring: only while downloading and
  /// when the size is known. The leading side is always the Golpo mark; the minimal presentation is
  /// the ring alone.
  var compactPercent: String? {
    state.phase == .downloading ? text.percent : nil
  }

  /// The link a tap on the activity opens (the Downloads tab), always.
  var tapLink: URL { DownloadActivityCommand.downloadsLink }

  /// The words of the island's alert when a title finishes (it makes the island expand for a
  /// moment); nil for any other state.
  var finishedAlert: (title: String, body: String)? {
    state.phase == .finished ? (text.status, state.title) : nil
  }
}
