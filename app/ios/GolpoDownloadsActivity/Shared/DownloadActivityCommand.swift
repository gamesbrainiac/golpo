import Foundation

/// What a Live Activity button (or a tap on the activity) asks the app to do (add-search-and-downloads
/// task 3.31). One command is a kind and, for the four that act on a download, the entry the
/// button was drawn for: the id travels in the button's intent, so a press can only ever reach the
/// entry that was shown, never "the current one". Dart validates it again against the queue
/// (`LiveActivityBridge.handle`). Foundation only (compiled into the app, the widget extension and
/// `make test-ios-rules`).
struct DownloadActivityCommand: Equatable, Hashable {
  enum Kind: String, CaseIterable {
    /// Pauses the entry; no app screen opens.
    case pause
    /// Resumes a paused entry.
    case resume
    /// Opens the app's own "Cancel <title>?" question; nothing is cancelled by this command.
    case confirmCancel
    /// Plays the finished book.
    case play
    /// Opens the Downloads tab (a tap on the activity).
    case openDownloads

    /// Whether the command names an entry.
    var needsEntry: Bool { self != .openDownloads }
  }

  let kind: Kind
  let entryId: String?

  /// Nil when [kind] needs an entry and [entryId] is missing or malformed; an entry given to
  /// `openDownloads` is dropped.
  init?(kind: Kind, entryId: String?) {
    self.kind = kind
    if kind.needsEntry {
      guard let id = entryId, Self.isValidEntryId(id) else { return nil }
      self.entryId = id
    } else {
      self.entryId = nil
    }
  }

  /// The rule of Dart's `QueueNotificationAction` and of `DownloadLimits.maxEntryIdLength`:
  /// letters, digits, `_` and `-`, one to 64 characters, ASCII only.
  static let maxEntryIdLength = 64

  static func isValidEntryId(_ id: String) -> Bool {
    let scalars = id.unicodeScalars
    guard (1...maxEntryIdLength).contains(scalars.count) else { return false }
    return scalars.allSatisfy {
      ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x41 && $0.value <= 0x5A)
        || ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "_" || $0 == "-"
    }
  }

  /// The map sent to Dart over `golpo/live_activity` (`command`).
  var wire: [String: Any] {
    var map: [String: Any] = ["command": kind.rawValue]
    if let id = entryId { map["entryId"] = id }
    return map
  }

  /// The link a tap on the activity opens: the Downloads tab. It carries nothing else.
  static let downloadsLink = URL(string: "golpo:///downloads")!

  /// Whether [url] is exactly [downloadsLink] (scheme, empty host, path, nothing more).
  static func isDownloadsLink(_ url: URL) -> Bool {
    url.scheme == "golpo" && (url.host ?? "").isEmpty && url.path == "/downloads"
      && url.query == nil && url.fragment == nil && url.user == nil && url.port == nil
  }
}

/// Where commands wait until Dart listens. The intents run inside the app process, possibly in a
/// launch the system made only for them, before any Dart code runs: a command is then kept (at most
/// [limit], oldest dropped) and Dart takes it when it attaches, as with the Android notification's
/// buttons.
final class DownloadActivityCommandHub {
  static let shared = DownloadActivityCommandHub()
  static let limit = 8

  private let lock = NSLock()
  private var pending: [DownloadActivityCommand] = []
  private var sink: ((DownloadActivityCommand) -> Void)?

  /// Sends [command] to Dart when it listens, else keeps it.
  func submit(_ command: DownloadActivityCommand) {
    lock.lock()
    let send = sink
    if send == nil {
      pending.append(command)
      if pending.count > Self.limit { pending.removeFirst(pending.count - Self.limit) }
    }
    lock.unlock()
    send?(command)
  }

  /// Dart listens from now on: [sink] gets every later command and the ones kept so far are
  /// returned, oldest first.
  func attach(_ sink: @escaping (DownloadActivityCommand) -> Void) -> [DownloadActivityCommand] {
    lock.lock()
    defer { lock.unlock() }
    self.sink = sink
    let kept = pending
    pending = []
    return kept
  }

  /// Dart stopped listening (tests, engine teardown).
  func detach() {
    lock.lock()
    sink = nil
    lock.unlock()
  }
}
