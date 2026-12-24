import Foundation

// The iOS engine's journal (add-search-and-downloads task 3.17): what the
// engine must still know about a transfer when the app was not running
// while the system moved its bytes (design D13, "deferred finalisation").
// Foundation only: compiled for macOS by `make test-ios-rules` too.
//
// One small JSON file, `<Application Support>/GolpoTransfer/journal.json`:
// * file protection `completeUntilFirstUserAuthentication` (class C): the
//   system may relaunch the app to finish a transfer after a reboot, while
//   the device is locked but has been unlocked once; class A (`complete`)
//   would make the journal unreadable then and the finished file would be
//   lost. Class C is also the default class of every other app file;
// * excluded from backup (`isExcludedFromBackup`, on the directory);
// * ids, states, byte counts, validators, host names, allowlist patterns
//   and the NAMES of descriptor headers. Never a URL, a path, a header
//   value or resume data: the container path changes between launches and
//   updates, and the request (with its headers) is held by the system's
//   background session, not by Golpo.

/// One transfer the engine is responsible for.
struct JournalRecord: Codable, Equatable {
  enum State: String, Codable {
    /// A background task runs (or waits for a network).
    case running
    /// The body is in the segment file and not yet in the part file.
    case segment
    /// Every byte is in the part file; `bytes` says how many.
    case finished
    /// Stopped with `kind` and `detail` while nobody was listening.
    case failed
  }

  var id: String
  /// The start this record belongs to; tasks carry it in `taskDescription`
  /// (`<id>|<token>`), so a task of an earlier start is recognised as stale.
  var token: String
  var state: State
  /// The part file's length when the task was made.
  var baseLength: Int64
  var expectedBytes: Int64
  var limit: Int64
  var unknownSize: Bool
  /// The task asked for `Range: bytes=<baseLength>-`.
  var resuming: Bool
  /// The task continues an earlier one from resume data.
  var fromResumeData: Bool
  /// The validators sent in `If-Range`.
  var etag: String?
  var lastModified: String?
  /// The normalised host of the descriptor's URL (descriptor headers go
  /// there only).
  var originHost: String
  var allowlist: [String]
  /// Lower-case names of the descriptor headers (never their values).
  var headerNames: [String]
  /// [BackgroundTransferEngine.resumeKey] of the start: a hash, no value.
  var resumeKey: String?
  /// Hosts a redirect was vetted for by this engine (in-process only).
  var vettedHosts: [String] = []
  var redirects: Int = 0
  var retries: Int = 0
  var restarts: Int = 0
  /// Facts of the response, kept when the body is moved to the segment
  /// file, so the segment can be finished at the next launch.
  var status: Int?
  var finalHost: String?
  var responseEtag: String?
  var responseLastModified: String?
  var contentRangeStart: Int64?
  var declaredLength: Int64?
  var segmentBytes: Int64?
  /// The connection metrics were seen and every hop passed (nil: none seen).
  var hopsChecked: Bool?
  /// Why a hop in the metrics failed the rules, and as which kind.
  var hopRefusal: String?
  var hopRefusalKind: String?
  /// `Retry-After` of a 429 or 503, in seconds.
  var retryAfter: TimeInterval?
  var bytes: Int64?
  var kind: String?
  var detail: String?
  var updated: Date = Date()
  #if DEBUG
    /// DEBUG COMPILES ONLY (add-reference-plugins task 4.20): the
    /// development hosts of the start, so the hop audit of a task finished
    /// while the app was away applies the same exemption.
    var devHosts: DevHostExemption? = nil
  #endif

  /// Forgets the facts of the last response (a new task follows).
  mutating func clearResponse() {
    status = nil
    finalHost = nil
    responseEtag = nil
    responseLastModified = nil
    contentRangeStart = nil
    declaredLength = nil
    segmentBytes = nil
    hopsChecked = nil
    hopRefusal = nil
    hopRefusalKind = nil
    retryAfter = nil
    redirects = 0
    vettedHosts = []
  }

  /// `If-Range`: a strong ETag, else Last-Modified.
  static func ifRange(etag: String?, lastModified: String?) -> String? {
    if let e = etag, e.hasPrefix("\"") { return e }
    return lastModified
  }
}

/// The records, persisted on every change. Not thread-safe: the engine
/// uses it on its one serial queue.
final class TransferJournal {
  let directory: URL
  private(set) var records: [String: JournalRecord] = [:]

  var file: URL { directory.appendingPathComponent("journal.json") }

  /// The segment file of [id] (`<entryId>-<ordinal>.seg`): the body of a
  /// finished task, moved here inside the system's callback (its temporary
  /// file is deleted when the callback returns). Same volume as the part
  /// files, so the move is a rename.
  func segmentFile(_ id: String) -> URL {
    directory.appendingPathComponent("segments", isDirectory: true)
      .appendingPathComponent(id.replacingOccurrences(of: "/", with: "-") + ".seg")
  }

  init(directory: URL) {
    self.directory = directory
    load()
  }

  /// Reads the file again (at launch: another process may have written it).
  func reload() {
    records = [:]
    load()
  }

  /// The journal of the current container.
  static func current() -> TransferJournal {
    let support =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSTemporaryDirectory())
    return TransferJournal(directory: support.appendingPathComponent("GolpoTransfer", isDirectory: true))
  }

  subscript(id: String) -> JournalRecord? { records[id] }

  func put(_ record: JournalRecord) {
    var r = record
    r.updated = Date()
    records[r.id] = r
    save()
  }

  func remove(_ id: String) {
    if records.removeValue(forKey: id) != nil { save() }
  }

  private func load() {
    guard let data = try? Data(contentsOf: file) else { return }
    guard let decoded = try? JSONDecoder().decode([JournalRecord].self, from: data) else {
      TransferLog.i("journal: unreadable, starting empty")
      return
    }
    for r in decoded where splitTransferId(r.id) != nil { records[r.id] = r }
  }

  /// Creates the directories with backup exclusion and class C protection.
  func prepare() throws {
    let fm = FileManager.default
    let attributes: [FileAttributeKey: Any] = [
      .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
    ]
    try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: attributes)
    try fm.createDirectory(
      at: directory.appendingPathComponent("segments", isDirectory: true),
      withIntermediateDirectories: true, attributes: attributes)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    var dir = directory
    try dir.setResourceValues(values)
  }

  private func save() {
    do {
      try prepare()
      let data = try JSONEncoder().encode(records.values.sorted { $0.id < $1.id })
      #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      #else
        try data.write(to: file, options: [.atomic])
      #endif
    } catch {
      TransferLog.i("journal: not saved, \(TransferLog.describe(error))")
    }
  }
}
