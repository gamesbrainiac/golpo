import Foundation
import os

/// The iOS transfer engine's log: subsystem `me.nafiulis.golpo`, category
/// `GolpoTransfer` (the Android engine's logcat tag). Read it with
///
/// ```
/// xcrun simctl spawn booted log stream --level info \
///   --predicate 'category == "GolpoTransfer"'          # simulator
/// ```
///
/// or Console.app on the Mac with the iPhone selected, searching
/// `category:GolpoTransfer`. Every state change and failure leaves one line
/// naming the transfer id (`<entryId>/<ordinal>`, host-generated), host
/// names, HTTP statuses, error domains and codes. Never a full path (at most
/// the last two components), a query string, a header or a token: error
/// texts go through [clean] first. Lines are logged `public` because they
/// carry nothing private by construction.
enum TransferLog {
  static let subsystem = "me.nafiulis.golpo"
  static let category = "GolpoTransfer"

  private static let logger = Logger(subsystem: subsystem, category: category)

  /// Replaced by the host check (`make test-ios-rules`).
  static var sink: ((String) -> Void)?

  static func i(_ line: String) {
    if let sink = sink {
      sink(line)
      return
    }
    logger.notice("\(line, privacy: .public)")
  }

  /// `Domain code` (and a cleaned description) of an error.
  static func describe(_ error: Error) -> String {
    let ns = error as NSError
    var text = "\(ns.domain) \(ns.code)"
    if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
      text += " (\(underlying.domain) \(underlying.code))"
    }
    return text
  }

  /// The last two components of [url] (`entry-1/0.part`).
  static func short(_ url: URL) -> String {
    let parts = url.pathComponents.suffix(2)
    return parts.joined(separator: "/")
  }

  /// [text] with anything path-, query- or credential-like removed.
  static func clean(_ text: String?) -> String {
    guard var t = text, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
    let rules: [(String, String)] = [
      ("(?:[A-Za-z][A-Za-z0-9+.-]*://)?[^\\s]*/[^\\s]*", "<path>"),
      ("[?&#][^\\s]*", ""),
      (
        "(?i)(bearer|basic|token|key|auth\\w*|cookie|sig\\w*)(?:\\s*[=:]\\s*|\\s+)(?:bearer\\s+|basic\\s+)?\\S+",
        "$1 <hidden>"
      ),
    ]
    for (pattern, template) in rules {
      t = t.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
    return String(t.prefix(200))
  }
}
