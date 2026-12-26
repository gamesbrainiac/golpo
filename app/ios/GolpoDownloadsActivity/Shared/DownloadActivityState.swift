import Foundation

/// What the download Live Activity shows now: one activity stands for the
/// whole queue, so the title of the current download is part of the state
/// (the next book replaces it) and every other waiting title is only
/// counted. Compiled into the app (which sends it) and into the widget
/// extension (which draws it); Foundation only, so `make test-ios-rules`
/// runs it on the Mac.
///
/// The lock screen shows this to anyone: a title, counts, sizes and fixed
/// words, nothing else. There is no field for a reason, a source or an
/// address, and no phase for a download that is still being prepared.
struct DownloadActivityState: Codable, Hashable {
  enum Phase: String, Codable, CaseIterable {
    case downloading, paused, needsAttention, finished
  }

  /// Longest title in Unicode scalars (`DownloadsPolicy.maxTextChars`). Keeps
  /// the state far below ActivityKit's limit of 4 KB.
  static let maxTitleLength = 200
  static let fallbackTitle = "Audiobook"
  static let maxBytes: Int64 = 1 << 50
  static let maxSeconds = 7 * 24 * 3600
  static let maxQueued = 9999

  let title: String
  let phase: Phase
  let bytesDone: Int64
  /// 0 when the size is not known: no bar and no percent then.
  let totalBytes: Int64
  /// The app's estimate, nil when it has none.
  let secondsLeft: Int?
  /// Titles waiting behind the current one.
  let queued: Int
  /// The queue entry the title belongs to: what the buttons act on, never drawn. Nil when none was
  /// sent or it is not a well-formed id (`DownloadActivityCommand.isValidEntryId`): the buttons
  /// are then not offered, so a button can never act on an entry other than the one shown.
  let entryId: String?

  init(
    title: String, phase: Phase, bytesDone: Int64 = 0, totalBytes: Int64 = 0,
    secondsLeft: Int? = nil, queued: Int = 0, entryId: String? = nil
  ) {
    let total = min(max(totalBytes, 0), Self.maxBytes)
    let done = min(max(bytesDone, 0), Self.maxBytes)
    self.title = Self.safeTitle(title)
    self.phase = phase
    self.totalBytes = total
    self.bytesDone = total > 0 ? min(done, total) : done
    self.secondsLeft = secondsLeft.map { min(max($0, 0), Self.maxSeconds) }
    self.queued = min(max(queued, 0), Self.maxQueued)
    self.entryId = entryId.flatMap { DownloadActivityCommand.isValidEntryId($0) ? $0 : nil }
  }

  /// Reads the map Dart sends (task 3.32): `title`, `phase` (a `Phase` name),
  /// `bytesDone`, `totalBytes`, `secondsLeft`, `queued`, `entryId`. Nil when the title or
  /// the phase is missing or unknown; other keys are ignored.
  init?(channel map: [String: Any]) {
    guard let title = map["title"] as? String,
      let phase = (map["phase"] as? String).flatMap(Phase.init(rawValue:))
    else { return nil }
    self.init(
      title: title, phase: phase,
      bytesDone: (map["bytesDone"] as? NSNumber)?.int64Value ?? 0,
      totalBytes: (map["totalBytes"] as? NSNumber)?.int64Value ?? 0,
      secondsLeft: (map["secondsLeft"] as? NSNumber)?.intValue,
      queued: (map["queued"] as? NSNumber)?.intValue ?? 0,
      entryId: map["entryId"] as? String)
  }

  /// 0 to 100, rounded down as in the Downloads tab; nil when the size is not
  /// known.
  var percent: Int? {
    if phase == .finished { return 100 }
    return totalBytes > 0 ? Int(bytesDone * 100 / totalBytes) : nil
  }

  // The rule of Android's `SafeNotificationText` (QueueNotification.kt): a
  // word that is, or holds, a link or a `name=value` pair is dropped.
  private static let linkLike =
    #"(?i)\S*(?:[a-z][a-z0-9+.-]*://|www\.|[?&#]\S*=|\b(?:token|key|apikey|api_key|auth\w*|sig\w*|bearer)\s*[=:])\S*"#
  // An e-mail, a host name (a well-known top-level name, or a port or a path), an IPv4 address and a
  // file path: the patterns of `OutsideAppText` (`outside_app_text.dart`).
  private static let addressLike =
    #"(?i)\S+@\S+\.\S+|\S*\b(?:[a-z0-9-]+\.)+(?:com|net|org|io|app|dev|info|biz|co|me|tv|xyz|ru|cn|uk|de|fr|nl|eu|st|ws|tk|pw|su|ai|gg|vip|pro|club|fun|live|space|store|shop|tech|win|work|world|zone|jp|br|au|ca|es|pl|se|ch|cz|us|cc|to|ly|site|online|top|cloud|link|click|download|stream)\b\S*|\S*\b(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d{2,5}|/)\S*|\S*\b\d{1,3}(?:\.\d{1,3}){3}\b\S*|(?:^|\s)(?:~|\.{1,2})?/[^\s/]+/\S*|\b[a-z]:\\\S*"#
  // Bidi marks, overrides and isolates (`DownloadsText.plain`).
  private static let bidi = "[\\u061C\\u200E\\u200F\\u202A-\\u202E\\u2066-\\u2069]"
  private static let control = "[\\u0000-\\u001F\\u007F-\\u009F]"

  static func safeTitle(_ text: String) -> String {
    func replace(_ s: String, _ pattern: String, _ with: String) -> String {
      s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }
    var out = replace(text, control, " ")
    out = replace(out, bidi, "")
    // Word by word, each cut to 201 characters: the patterns back-track, and a very long "word"
    // must not stall the activity.
    out = out.split(whereSeparator: { $0 == " " }).map { String($0.prefix(201)) }
      .filter {
        $0.range(of: linkLike, options: .regularExpression) == nil
          && $0.range(of: addressLike, options: .regularExpression) == nil
      }.joined(separator: " ")
    out = replace(out, "\\s+", " ").trimmingCharacters(in: .whitespaces)
    if out.isEmpty { return fallbackTitle }
    let scalars = out.unicodeScalars
    if scalars.count <= maxTitleLength { return out }
    let head = String(String.UnicodeScalarView(scalars.prefix(maxTitleLength - 1)))
    return head.trimmingCharacters(in: .whitespaces) + "…"
  }
}
