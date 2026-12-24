import Foundation

// DBR-206 (add-librivox-debrid design D9): the iOS journal never stores a
// URL. A TorBox link carries the listener's key as `?token=`; the system's
// background-transfer daemon holds the request, Golpo's journal must not.
// Structural proof, three parts:
//  1. every stored field of `JournalRecord` is listed here by name and type
//     (a new field fails this check until someone reviews it), and none is
//     a `URL`, `Data` or a dictionary;
//  2. a record filled in as the engine fills it for a sentinel URL (the host
//     only, header NAMES only) is saved and the file text holds no part of
//     the URL: no scheme, path, query, key;
//  3. negative control: the same detector finds the sentinel when a record's
//     free-text field is made to hold it, so the check can fail.
// The free-text fields (`kind`, `detail`, `hopRefusal`, `hopRefusalKind`)
// are written by the engine from fixed texts and `TransferLog.describe`
// (error domain and code); they never receive a URL.

/// Runs the checks; [expect] is the harness's.
func checkJournalNeverStoresAUrl(scratch: URL, expect: (Bool, @autoclosure () -> String) -> Void) {
  let sentinel = "https://nexus-1.weur.tb-cdn.st/dl/f1.mp3?token=TEST-KEY&file_id=1"
  let parts = ["TEST-KEY", "token=", "https://", "/dl/f1.mp3", "file_id"]

  // JSONEncoder writes "/" as "\/": undo that so a URL is seen as written.
  func leaks(_ text: String) -> [String] {
    let plain = text.replacingOccurrences(of: "\\/", with: "/")
    return parts.filter { plain.contains($0) }
  }

  // 1. The fields.
  var pinned: [String: String] = [
    "id": "String", "token": "String", "state": "State", "baseLength": "Int64", "expectedBytes": "Int64",
    "limit": "Int64", "unknownSize": "Bool", "resuming": "Bool", "fromResumeData": "Bool",
    "etag": "Optional<String>", "lastModified": "Optional<String>", "originHost": "String",
    "allowlist": "Array<String>", "headerNames": "Array<String>", "resumeKey": "Optional<String>",
    "vettedHosts": "Array<String>", "redirects": "Int", "retries": "Int", "restarts": "Int",
    "status": "Optional<Int>", "finalHost": "Optional<String>", "responseEtag": "Optional<String>",
    "responseLastModified": "Optional<String>", "contentRangeStart": "Optional<Int64>",
    "declaredLength": "Optional<Int64>", "segmentBytes": "Optional<Int64>", "hopsChecked": "Optional<Bool>",
    "hopRefusal": "Optional<String>", "hopRefusalKind": "Optional<String>",
    "retryAfter": "Optional<Double>", "bytes": "Optional<Int64>", "kind": "Optional<String>",
    "detail": "Optional<String>", "updated": "Date",
  ]
  #if DEBUG
    // Development hosts (add-reference-plugins task 4.20, DEBUG compiles
    // only): host names and one IPv4 address, never a URL.
    pinned["devHosts"] = "Optional<DevHostExemption>"
  #endif
  var record = JournalRecord(
    id: "entry-1/0", token: "t1", state: .running, baseLength: 400, expectedBytes: 1000, limit: 1000,
    unknownSize: false, resuming: true, fromResumeData: false, etag: "\"v1\"",
    originHost: URL(string: sentinel)!.host!, allowlist: ["*.weur.tb-cdn.st"], headerNames: ["authorization"],
    resumeKey: "0123abcd")
  var seen: [String: String] = [:]
  for child in Mirror(reflecting: record).children {
    if let name = child.label { seen[name] = "\(type(of: child.value))" }
  }
  expect(seen == pinned, "the journal record's fields are exactly the reviewed ones: \(seen)")
  expect(
    !seen.values.contains { $0.contains("URL") || $0.contains("Data") || $0.contains("Dictionary") },
    "no journal field is a URL, Data or a dictionary")

  // 2. A fully filled record, as the engine fills it, saved and read as text.
  record.finalHost = "nexus-2.weur.tb-cdn.st"
  record.responseEtag = "\"v2\""
  record.responseLastModified = "Wed, 21 Oct 2015 07:28:00 GMT"
  record.status = 403
  record.hopRefusal = "a host not on the plugin's allowlist"
  record.hopRefusalKind = "unsafeLink"
  record.kind = "unsafeLink"
  record.detail = "NSURLErrorDomain -1202"
  record.vettedHosts = ["nexus-2.weur.tb-cdn.st"]
  let dir = scratch.appendingPathComponent("JournalNeverUrl")
  let journal = TransferJournal(directory: dir)
  journal.put(record)
  let text = (try? String(contentsOf: journal.file, encoding: .utf8)) ?? ""
  expect(!text.isEmpty, "the journal file was written")
  expect(text.contains("nexus-1.weur.tb-cdn.st"), "the origin host is what the journal keeps")
  expect(leaks(text).isEmpty, "the journal text holds no part of the URL: \(leaks(text))")
  // The segment file name is the id, never a URL.
  expect(leaks(journal.segmentFile(record.id).path).isEmpty, "the segment path holds no part of the URL")

  // 3. Negative control.
  var bad = record
  bad.detail = sentinel
  journal.put(bad)
  let badText = (try? String(contentsOf: journal.file, encoding: .utf8)) ?? ""
  expect(leaks(badText).count == parts.count, "control: the detector finds a URL put in a field: \(leaks(badText))")
  try? FileManager.default.removeItem(at: dir)
}
