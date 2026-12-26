import Foundation

/// The words of the Live Activity, seen and spoken, made from a state. The
/// wording is the Downloads tab's (`downloads_text.dart`). Foundation only
/// (`make test-ios-rules`).
struct DownloadActivityText {
  let state: DownloadActivityState
  /// The app has not updated the activity for a while (it is suspended while
  /// the system goes on downloading): the time left is no longer true and is
  /// not shown.
  var stale = false

  /// The word beside the title.
  var status: String {
    switch state.phase {
    case .downloading: return "Downloading"
    case .paused: return "Paused"
    case .needsAttention: return "Needs attention"
    case .finished: return "Ready to play"
    }
  }

  /// "64%", nil when the size is not known.
  var percent: String? { state.percent.map { "\($0)%" } }

  /// 0 to 1 for the bar and the ring, nil when the size is not known.
  var fraction: Double? { state.percent.map { Double($0) / 100 } }

  /// "210 MB of 500 MB · 12 min left"
  var detail: String {
    switch state.phase {
    case .needsAttention: return "Open Golpo to continue"
    case .finished: return state.totalBytes > 0 ? Self.size(state.totalBytes) : ""
    case .downloading, .paused:
      return [sizes, timeLeft].compactMap { $0 }.joined(separator: " · ")
    }
  }

  var sizes: String {
    state.totalBytes > 0
      ? "\(Self.size(state.bytesDone)) of \(Self.size(state.totalBytes))"
      : "\(Self.size(state.bytesDone)) so far"
  }

  var timeLeft: String? { minutesLeft.map(Self.timeLeft) }

  /// "2 queued", nil when nothing waits.
  var queued: String? { state.queued > 0 ? "\(state.queued) queued" : nil }

  /// What VoiceOver says first: the status and the title ("Downloading, Dracula").
  var spokenLabel: String { "\(status), \(state.title)" }

  /// The progress as words, never a bare number: "42 percent, 210 megabytes of 500 megabytes,
  /// 12 minutes left, 2 queued". Empty for a finished title with nothing waiting.
  var spokenValue: String {
    var parts: [String] = []
    switch state.phase {
    case .needsAttention: parts.append(detail)
    case .finished: break
    case .downloading, .paused:
      if let percent = state.percent { parts.append("\(percent) percent") }
      parts.append(Self.spokenSizes(sizes))
      if let minutes = minutesLeft { parts.append(Self.timeLeftSpoken(minutes)) }
    }
    if let queued = queued { parts.append(queued) }
    return parts.joined(separator: ", ")
  }

  /// The whole activity as one VoiceOver sentence.
  var spoken: String {
    spokenValue.isEmpty ? spokenLabel : "\(spokenLabel), \(spokenValue)"
  }

  private var minutesLeft: Int? {
    guard state.phase == .downloading, !stale, let seconds = state.secondsLeft else { return nil }
    return (seconds + 59) / 60
  }

  /// "126 MB", "1.5 GB", "800 KB" (decimal units).
  static func size(_ bytes: Int64) -> String {
    func trim(_ v: Double) -> String {
      if v >= 100 { return String(Int(v.rounded())) }
      let s = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), v)
      return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
    }
    if bytes >= 1_000_000_000 { return "\(trim(Double(bytes) / 1e9)) GB" }
    if bytes >= 1_000_000 { return "\(trim(Double(bytes) / 1e6)) MB" }
    return "\((bytes + 999) / 1000) KB"
  }

  static func timeLeft(_ minutes: Int) -> String {
    if minutes < 1 { return "Less than a minute left" }
    if minutes < 60 { return "\(minutes) min left" }
    let (h, m) = (minutes / 60, minutes % 60)
    return m == 0 ? "\(h) h left" : "\(h) h \(m) min left"
  }

  static func timeLeftSpoken(_ minutes: Int) -> String {
    func unit(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
    if minutes < 1 { return "less than a minute left" }
    if minutes < 60 { return "\(unit(minutes, "minute")) left" }
    let (h, m) = (minutes / 60, minutes % 60)
    return m == 0
      ? "\(unit(h, "hour")) left" : "\(unit(h, "hour")) \(unit(m, "minute")) left"
  }

  /// "210 megabytes of 1 gigabyte": VoiceOver reads "MB" as letters.
  private static func spokenSizes(_ text: String) -> String {
    var words = text.components(separatedBy: " ")
    let names = ["GB": "gigabyte", "MB": "megabyte", "KB": "kilobyte"]
    for i in words.indices.dropFirst() {
      if let name = names[words[i]] { words[i] = words[i - 1] == "1" ? name : name + "s" }
    }
    return words.joined(separator: " ")
  }
}
