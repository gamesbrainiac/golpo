import Foundation

// The response and error rules of the iOS transfer engine
// (add-search-and-downloads task 3.17): what a finished task's answer means
// (append, replace, restart, retry or fail, as the Dart
// `HttpRangeEngine._receive` and Android's `RangeTransfer.kt` decide) and
// which failure kind a URL error is. Foundation only: checked on the Mac by
// `make test-ios-rules`.

enum ResponseRules {
  enum Outcome {
    case append
    case replace
    case restart(String)
    case retry(kind: String, detail: String, retryAfter: TimeInterval?)
    case fail(kind: String, detail: String)
  }

  /// The response rules of the Dart `HttpRangeEngine._receive` (as in
  /// `RangeTransfer.kt`), on the facts recorded with the body.
  static func judge(_ r: JournalRecord, segmentBytes: Int64) -> Outcome {
    guard let status = r.status else { return .fail(kind: "unknown", detail: "no HTTP answer") }
    if r.fromResumeData && (status == 200 || status == 206) {
      // A task continued from resume data: the system resumed the earlier
      // task's request itself, and the body is that request's whole answer
      // (from `baseLength`). A full body instead (the server ignored the
      // range) is recognised by its size and replaces the part file.
      let changed =
        (r.etag != nil && r.responseEtag != nil && r.responseEtag != r.etag)
        || (r.lastModified != nil && r.responseLastModified != nil && r.responseLastModified != r.lastModified)
      if changed { return .restart("validator changed") }
      if !r.unknownSize && r.baseLength > 0 && r.baseLength + segmentBytes != r.expectedBytes
        && segmentBytes == r.expectedBytes
      {
        return .replace
      }
      return .append
    }
    switch status {
    case 200:
      return .replace
    case 206:
      if !r.resuming { return .fail(kind: "unknown", detail: "partial answer to a full request") }
      let changed =
        (r.etag != nil && r.responseEtag != nil && r.responseEtag != r.etag)
        || (r.lastModified != nil && r.responseLastModified != nil && r.responseLastModified != r.lastModified)
      if changed { return .restart("validator changed") }
      // A task continued from resume data asked for a later range itself.
      if !r.fromResumeData && r.contentRangeStart != r.baseLength { return .restart("range mismatch") }
      return .append
    case 416:
      return r.resuming ? .restart("range not satisfiable") : .fail(kind: "server", detail: "HTTP 416")
    case 401, 403, 410:
      return .fail(kind: "linkRejected", detail: "HTTP \(status)")
    case 408:
      return .retry(kind: "server", detail: "HTTP 408", retryAfter: nil)
    case 429, 503:
      return .retry(kind: "server", detail: "HTTP \(status)", retryAfter: r.retryAfter)
    case 500...599:
      return .retry(kind: "server", detail: "HTTP \(status)", retryAfter: nil)
    case 300...399:
      return .fail(kind: "unknown", detail: "redirect not followed (HTTP \(status))")
    case 400...499:
      return .fail(kind: "notFound", detail: "HTTP \(status)")
    default:
      return .fail(kind: "unknown", detail: "HTTP \(status)")
    }
  }

  /// `storageFull` for a full disk, else `unknown` with [what] and the code.
  static func fileFailure(_ error: Error, _ what: String) -> (String, String) {
    if isStorageFull(error) { return ("storageFull", "no space left for the part file") }
    let ns = error as NSError
    return ("unknown", "\(what) (\(ns.domain) \(ns.code))")
  }

  static func isStorageFull(_ error: Error) -> Bool {
    var e: NSError? = error as NSError
    while let ns = e {
      if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(ENOSPC) || ns.code == Int(EDQUOT)) { return true }
      if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError { return true }
      e = ns.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    return false
  }

  /// The first byte of `Content-Range: bytes <first>-<last>/<length|*>`.
  static func contentRangeStart(_ value: String?) -> Int64? {
    guard let v = value?.trimmingCharacters(in: .whitespaces) else { return nil }
    guard v.count > 6, v.lowercased().hasPrefix("bytes"),
      v.dropFirst(5).first == " " || v.dropFirst(5).first == "\t"
    else { return nil }
    let rest = v.dropFirst(5).drop(while: { $0 == " " || $0 == "\t" })
    let parts = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }
    let range = parts[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
    guard range.count == 2, let first = Int64(range[0]), let last = Int64(range[1]), last >= first,
      parts[1] == "*" || Int64(parts[1]) != nil
    else { return nil }
    return first
  }

  static func retryAfterSeconds(_ value: String?) -> TimeInterval? {
    guard let v = value?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return nil }
    if let s = Int64(v) { return s < 0 ? nil : TimeInterval(s) }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "GMT")
    f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    guard let at = f.date(from: v) else { return nil }
    return max(0, at.timeIntervalSinceNow)
  }
  /// The failure kind of a URL error, its fixed detail, and whether it is
  /// worth retrying.
  static func classify(_ ns: NSError) -> (String, String, Bool) {
    if isStorageFull(ns) { return ("storageFull", "no space left for the download", false) }
    guard ns.domain == NSURLErrorDomain else {
      return ("unknown", "transfer error (\(ns.domain) \(ns.code))", false)
    }
    switch ns.code {
    case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
      NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid,
      NSURLErrorClientCertificateRejected, NSURLErrorClientCertificateRequired:
      return ("unsafeLink", "secure connection failed (certificate not trusted, \(ns.code))", false)
    case NSURLErrorAppTransportSecurityRequiresSecureConnection:
      return ("unsafeLink", "the system refused an insecure connection", false)
    case NSURLErrorHTTPTooManyRedirects:
      return ("unknown", "too many redirects", false)
    case NSURLErrorRedirectToNonExistentLocation, NSURLErrorBadURL, NSURLErrorUnsupportedURL:
      return ("unknown", "bad redirect", false)
    case NSURLErrorDataLengthExceedsMaximum:
      return ("tooMuchData", "the server sent more than the declared size", false)
    case NSURLErrorCannotCreateFile, NSURLErrorCannotOpenFile, NSURLErrorCannotCloseFile,
      NSURLErrorCannotWriteToFile, NSURLErrorCannotRemoveFile, NSURLErrorCannotMoveFile:
      return ("unknown", "the download could not be written (\(ns.code))", false)
    case NSURLErrorTimedOut:
      return ("network", "connection stalled", true)
    case NSURLErrorNetworkConnectionLost:
      return ("network", "connection dropped", true)
    case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff,
      NSURLErrorCallIsActive:
      return ("network", "no allowed network (\(ns.code))", true)
    case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
      return ("network", "name lookup failed (\(ns.code))", true)
    case NSURLErrorCannotConnectToHost:
      return ("network", "connection failed", true)
    case NSURLErrorSecureConnectionFailed:
      return ("network", "secure connection dropped", true)
    case NSURLErrorBackgroundSessionWasDisconnected:
      return ("network", "the background transfer service was disconnected", true)
    case NSURLErrorBadServerResponse, NSURLErrorCannotParseResponse, NSURLErrorZeroByteResource:
      return ("network", "unreadable answer (\(ns.code))", true)
    default:
      return ("unknown", "transfer error (URL error \(ns.code))", false)
    }
  }
}
