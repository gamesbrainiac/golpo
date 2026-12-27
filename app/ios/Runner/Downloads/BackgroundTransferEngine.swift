import Foundation
import UIKit

/// The iOS background transfer engine (add-search-and-downloads task 3.17;
/// design D8, D12, D13): one background `URLSession`
/// ([sessionIdentifier]), one download task per file, answered through
/// [DownloadsChannel] with the same channel contract as the Android engine.
///
/// ## How a file moves
/// 1. `start` validates what Dart sent ([TransferSpec.parse]), measures the
///    part file (its length is the truth; a part without a validator to
///    resume against is truncated), checks the URL ([UrlRules.check]) and
///    pre-resolves its host ([PreResolver]: every address must be public),
///    then makes a download task for `Range: bytes=<length>-` with
///    `If-Range`, and records it in the [TransferJournal].
/// 2. The system moves the bytes, also while the app is suspended or not
///    running (`sessionSendsLaunchEvents`: it relaunches the app in the
///    background to deliver the result).
/// 3. "Deferred finalisation": in `didFinishDownloadingTo` the body is
///    moved (a rename on the same volume) into the engine's segment file:
///    the system deletes its temporary file when the callback returns. When
///    the task completes, the response is judged (status, range, validators,
///    size, the hops of its connection metrics) and the segment is appended
///    to the part file (or replaces it, for a full answer). Hash,
///    decryption and hand-off are Dart's next steps, run when the app runs.
/// 4. The result goes to Dart as an event when Dart listens and started the
///    transfer; otherwise it stays in the journal (`finished` or `failed`)
///    and `recovered()` reports it at the next launch, exactly once (the
///    reconciler acknowledges it).
///
/// ## Security (identical in outcome to the Dart and Kotlin engines)
/// HTTPS only, the allowlist and the URL rules on every hop, at most 5
/// redirects, descriptor headers only to the descriptor's own host, every
/// resolved address public, the size limit enforced while bytes arrive and
/// again on the finished body, no cache, no cookies, no credentials,
/// default TLS trust only, no App Transport Security exception. What the
/// background session does not let the engine do (pin the connection to
/// the vetted address; see every redirect when the system follows it
/// without the app) is checked afterwards from the connection metrics, and
/// a body that fails is thrown away. See `PreResolution.swift` for the
/// residual DNS-rebinding window.
///
/// Everything runs on one serial [queue]; the session's delegate queue
/// targets it too.
final class BackgroundTransferEngine: NSObject {
  static let shared = BackgroundTransferEngine()
  static let sessionIdentifier = "me.nafiulis.golpo.downloads"

  let queue = DispatchQueue(label: "me.nafiulis.golpo.downloads")

  private var sessionStorage: URLSession?
  private var journalStorage: TransferJournal?

  /// Called with each event map (on [queue]); set while Dart listens.
  private var emitter: (([String: Any]) -> Void)?
  /// Ids Dart started through the current listener.
  private var live = Set<String>()
  /// The token of the latest start of each id in this process; a pause,
  /// cancel or acknowledge clears it, so a start still preparing its task
  /// stops.
  private var current: [String: String] = [:]
  /// Resume data of stopped tasks, by id. Memory only: it contains the
  /// request, headers included.
  private var resumeData: [String: ResumeEntry] = [:]
  /// Why the engine itself cancelled a task, by task identifier.
  private var stopReasons: [Int: StopReason] = [:]
  private var progressMarks: [String: (at: Date, bytes: Int64)] = [:]
  private var restartAnnounced = Set<String>()

  /// The system's completion handler of a background launch (main thread).
  private var eventsFinished: (() -> Void)?
  private var finaliseTask: UIBackgroundTaskIdentifier = .invalid
  private var selfTestChecked = false

  /// Receives the callbacks of the debug-only self-test task (`TransferSelfTest`).
  var selfTestHandler: SelfTestHandler?

  struct ResumeEntry {
    let data: Data
    let baseLength: Int64
    let key: String
    let stored: Date
  }

  enum StopReason {
    case pause, cancel, acknowledge, replaced, stale
    case policy(kind: String, detail: String)
  }

  var session: URLSession {
    if let s = sessionStorage { return s }
    let config = Self.configuration()
    let delegateQueue = OperationQueue()
    delegateQueue.maxConcurrentOperationCount = 1
    delegateQueue.underlyingQueue = queue
    let s = URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
    sessionStorage = s
    return s
  }

  private var journal: TransferJournal {
    if let j = journalStorage { return j }
    let j = TransferJournal.current()
    journalStorage = j
    return j
  }

  /// The session's configuration (also read by the self-test).
  static func configuration() -> URLSessionConfiguration {
    let c = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
    c.sessionSendsLaunchEvents = true
    // User-initiated downloads: not left to the system's discretion.
    c.isDiscretionary = false
    // Per request (the Wi-Fi only rule and the one-off cellular override
    // are set on each request; the session allows what a request may ask).
    c.allowsCellularAccess = true
    c.allowsExpensiveNetworkAccess = true
    c.allowsConstrainedNetworkAccess = true
    c.urlCache = nil
    c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    c.httpCookieStorage = nil
    c.httpShouldSetCookies = false
    c.httpCookieAcceptPolicy = .never
    c.urlCredentialStorage = nil
    c.tlsMinimumSupportedProtocolVersion = .TLSv12
    c.timeoutIntervalForRequest = TransferLimits.requestTimeoutSeconds
    c.timeoutIntervalForResource = TransferLimits.resourceTimeoutSeconds
    c.httpMaximumConnectionsPerHost = 2
    return c
  }

  // MARK: - Launch

  /// Reconnects to the background session at launch, so the system can
  /// deliver what happened while the app was not running.
  func activate() {
    queue.async {
      _ = self.session
      self.journal.reload()
      TransferLog.i("engine: session ready, \(self.journal.records.count) journal record(s)")
      if !self.selfTestChecked {
        self.selfTestChecked = true
        SelfTestHandler.runIfRequested(self)
      }
    }
  }

  /// `application(_:handleEventsForBackgroundURLSession:completionHandler:)`
  /// for our session: the handler is called after
  /// `urlSessionDidFinishEvents` (main thread).
  func backgroundEvents(_ completion: @escaping () -> Void) {
    DispatchQueue.main.async {
      self.eventsFinished = completion
      TransferLog.i("engine: relaunched by the system for transfer events")
    }
    activate()
  }

  // MARK: - Listener

  func attach(_ emit: @escaping ([String: Any]) -> Void) {
    queue.async {
      // Ids of an earlier listener (a Dart restart) are earlier-process ids
      // now: `recovered()` reports them.
      self.live.removeAll()
      self.emitter = emit
    }
  }

  func detach() {
    queue.async {
      self.emitter = nil
      self.live.removeAll()
    }
  }

  private func emit(_ event: [String: Any]) { emitter?(event) }

  /// Whether a result of [id] reaches Dart now.
  private func delivers(_ id: String) -> Bool { emitter != nil && live.contains(id) }

  // MARK: - Commands (from the channel)

  func start(_ args: [String: Any], reply: @escaping (InvalidTransferSpec?) -> Void) {
    queue.async {
      let spec: TransferSpec
      do {
        spec = try TransferSpec.parse(args, staging: try StagingDirectory.current())
      } catch let e as InvalidTransferSpec {
        TransferLog.i("start \(Self.idText(args)): refused, \(e.message)")
        reply(e)
        return
      } catch {
        TransferLog.i("start \(Self.idText(args)): refused, \(TransferLog.describe(error))")
        reply(InvalidTransferSpec("arguments unreadable"))
        return
      }
      let token = UUID().uuidString
      self.current[spec.id] = token
      self.live.insert(spec.id)
      self.restartAnnounced.remove(spec.id)
      reply(nil)
      // A task of an earlier start of this id stops first (its resume data
      // kept), so two tasks never write one part file.
      self.stopTasks(of: spec.id, reason: .replaced, keepResume: true) {
        self.begin(spec, token: token)
      }
    }
  }

  func pause(_ id: String, reply: @escaping () -> Void) {
    queue.async {
      TransferLog.i("\(id): pause requested")
      self.forget(id)
      self.stopTasks(of: id, reason: .pause, keepResume: true) {
        self.journal.remove(id)
        try? FileManager.default.removeItem(at: self.journal.segmentFile(id))
        reply()
      }
    }
  }

  func cancel(_ id: String, reply: @escaping () -> Void) {
    queue.async {
      TransferLog.i("\(id): cancel requested")
      self.forget(id)
      self.resumeData.removeValue(forKey: id)
      self.stopTasks(of: id, reason: .cancel, keepResume: false) {
        self.journal.remove(id)
        try? FileManager.default.removeItem(at: self.journal.segmentFile(id))
        if let (entryId, ordinal) = splitTransferId(id),
          let part = try? StagingDirectory.current().partFile(entryId: entryId, ordinal: ordinal)
        {
          try? FileManager.default.removeItem(at: part)
        }
        reply()
      }
    }
  }

  func acknowledge(_ id: String, reply: @escaping () -> Void) {
    queue.async {
      TransferLog.i("\(id): acknowledged")
      self.forget(id)
      self.stopTasks(of: id, reason: .acknowledge, keepResume: true) {
        self.journal.remove(id)
        try? FileManager.default.removeItem(at: self.journal.segmentFile(id))
        reply()
      }
    }
  }

  /// `[{id, state: running|finished|failed, bytes?, kind?, detail?}]`:
  /// transfers of an earlier process (or of an earlier Dart listener). A
  /// body left in a segment by a process that died is finished first.
  func recovered(reply: @escaping ([[String: Any]]) -> Void) {
    queue.async {
      self.session.getAllTasks { tasks in
        self.queue.async {
          var alive = Set<String>()
          for task in tasks where task.state == .running || task.state == .suspended {
            guard let (id, token) = Self.key(task) else { continue }
            if let record = self.journal[id], record.token == token {
              alive.insert(id)
            } else if id != SelfTestHandler.id {
              TransferLog.i("\(id): a task of an earlier start, cancelled")
              self.stopReasons[task.taskIdentifier] = .stale
              task.cancel()
            }
          }
          for record in self.journal.records.values where record.state == .segment && !alive.contains(record.id) {
            self.settle(record.id, task: nil)
          }
          var out: [[String: Any]] = []
          for record in self.journal.records.values.sorted(by: { $0.id < $1.id }) {
            if self.live.contains(record.id) && self.current[record.id] == record.token { continue }
            switch record.state {
            case .running, .segment:
              if alive.contains(record.id) {
                out.append(["id": record.id, "state": "running"])
              } else {
                TransferLog.i("\(record.id): lost, the system no longer runs it")
                self.journal.remove(record.id)
              }
            case .finished:
              out.append(["id": record.id, "state": "finished", "bytes": NSNumber(value: record.bytes ?? -1)])
            case .failed:
              out.append([
                "id": record.id, "state": "failed", "kind": record.kind ?? "unknown",
                "detail": record.detail ?? "",
              ])
            }
          }
          TransferLog.i(
            "recovered: "
              + (out.isEmpty ? "none" : out.map { "\($0["id"]!) \($0["state"]!)" }.joined(separator: ", ")))
          reply(out)
        }
      }
    }
  }

  // MARK: - Starting

  private func forget(_ id: String) {
    live.remove(id)
    current.removeValue(forKey: id)
    progressMarks.removeValue(forKey: id)
  }

  private func stillCurrent(_ id: String, _ token: String) -> Bool { current[id] == token }

  private func begin(_ spec: TransferSpec, token: String) {
    let id = spec.id
    guard stillCurrent(id, token) else {
      TransferLog.i("\(id): stopped before its task was made")
      return
    }
    var length = Self.length(of: spec.partFile)
    var etag = spec.etag
    var lastModified = spec.lastModified
    if length > spec.limit
      || (length > 0 && (spec.unknownSize || length < spec.expectedBytes)
        && JournalRecord.ifRange(etag: etag, lastModified: lastModified) == nil)
    {
      do {
        try Self.truncate(spec.partFile)
      } catch {
        failBeforeTask(spec, token, ResponseRules.fileFailure(error, "part file error"))
        return
      }
      length = 0
      etag = nil
      lastModified = nil
      announceRestart(id)
    }
    TransferLog.i("\(id): start, part has \(length) of \(spec.expectedBytes) bytes")
    if !spec.unknownSize && length > 0 && length == spec.expectedBytes {
      completeNow(id, token: token, bytes: length)
      return
    }
    let target: CheckedTarget
    switch UrlRules.check(spec.urlText, allowlist: spec.allowlist) {
    case .refused(let reason):
      TransferLog.i("\(id): hop 0 refused, \(reason)")
      failBeforeTask(spec, token, ("unsafeLink", reason))
      return
    case .allowed(let t):
      target = t
    }
    // spec.addressExemption: nil except in a DEBUG compile started with
    // development hosts (add-reference-plugins task 4.20).
    PreResolver.vet(
      host: target.host, exemption: spec.allowlist.exemption(spec.addressExemption, for: target.host),
      queue: queue
    ) { vetting in
      guard self.stillCurrent(id, token) else {
        TransferLog.i("\(id): stopped before its task was made")
        return
      }
      switch vetting {
      case .refused(let reason):
        TransferLog.i("\(id): hop 0 to \(target.host) refused, \(reason)")
        self.failBeforeTask(spec, token, ("unsafeLink", reason))
      case .lookupFailed(let detail):
        TransferLog.i("\(id): hop 0 to \(target.host): \(detail)")
        self.failBeforeTask(spec, token, ("network", detail))
      case .allowed(let count):
        TransferLog.i("\(id): hop 0 to \(target.host) pre-resolved, \(count) address(es)")
        self.makeTask(spec, token: token, target: target, length: length, etag: etag, lastModified: lastModified)
      }
    }
  }

  /// What resume data must match to be reused: the URL without its query
  /// (a refreshed signature may differ), the header names and the network
  /// rule. A hash, so no value is kept.
  static func resumeKey(_ spec: TransferSpec) -> String {
    var base = spec.urlText
    if let q = base.firstIndex(where: { $0 == "?" || $0 == "#" }) { base = String(base[..<q]) }
    let names = spec.headers.keys.sorted().joined(separator: ",")
    return sha256(base + "\n" + names + "\n" + (spec.unmeteredOnly ? "u" : "a"))
  }

  private func makeTask(
    _ spec: TransferSpec, token: String, target: CheckedTarget, length: Int64, etag: String?,
    lastModified: String?
  ) {
    let id = spec.id
    let key = Self.resumeKey(spec)
    let resuming = length > 0
    let task: URLSessionDownloadTask
    var fromResume = false
    // Resume data of a paused or acknowledged task of this file, for the
    // same part length: on iOS the bytes of a running task stay in the
    // system's file until it finishes, so this is what keeps them (also
    // for a first transfer, from byte 0).
    if let entry = resumeData[id], entry.baseLength == length, entry.key == key {
      task = session.downloadTask(withResumeData: entry.data)
      fromResume = true
    } else {
      var request = URLRequest(
        url: target.url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
        timeoutInterval: TransferLimits.requestTimeoutSeconds)
      request.httpMethod = "GET"
      request.httpShouldHandleCookies = false
      Self.applyNetworkRule(&request, unmeteredOnly: spec.unmeteredOnly)
      for (name, value) in spec.headers { request.setValue(value, forHTTPHeaderField: name) }
      request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
      if resuming, let ifRange = JournalRecord.ifRange(etag: etag, lastModified: lastModified) {
        request.setValue("bytes=\(length)-", forHTTPHeaderField: "Range")
        request.setValue(ifRange, forHTTPHeaderField: "If-Range")
      }
      task = session.downloadTask(with: request)
    }
    resumeData.removeValue(forKey: id)
    task.taskDescription = "\(id)|\(token)"
    task.countOfBytesClientExpectsToSend = 2048
    task.countOfBytesClientExpectsToReceive = max(0, spec.limit - length)
    let record = JournalRecord(
      id: id, token: token, state: .running, baseLength: length, expectedBytes: spec.expectedBytes,
      limit: spec.limit, unknownSize: spec.unknownSize, resuming: resuming, fromResumeData: fromResume,
      etag: etag, lastModified: lastModified, originHost: target.host,
      allowlist: spec.allowlist.patterns.map { $0.text }, headerNames: spec.headers.keys.sorted(),
      resumeKey: key
    ).keepingDevHosts(of: spec)
    journal.put(record)
    task.resume()
    TransferLog.i(
      "\(id): task made for \(target.host), "
        + (fromResume ? "continuing from resume data" : (resuming ? "from byte \(length)" : "from zero"))
        + (spec.unmeteredOnly ? ", unmetered only" : ", any network"))
  }

  static func applyNetworkRule(_ request: inout URLRequest, unmeteredOnly: Bool) {
    request.allowsCellularAccess = !unmeteredOnly
    request.allowsExpensiveNetworkAccess = !unmeteredOnly
    request.allowsConstrainedNetworkAccess = !unmeteredOnly
  }

  private func failBeforeTask(_ spec: TransferSpec, _ token: String, _ failure: (String, String)) {
    guard stillCurrent(spec.id, token) else { return }
    deliverFailure(id: spec.id, token: token, record: nil, kind: failure.0, detail: failure.1)
  }

  private func completeNow(_ id: String, token: String, bytes: Int64) {
    TransferLog.i("\(id): already complete, \(bytes) bytes")
    if delivers(id) {
      forget(id)
      emit(["id": id, "type": "completed", "bytes": NSNumber(value: bytes)])
    }
  }

  // MARK: - Stopping

  /// Stops every task of [id] (also one of an earlier start or process),
  /// then runs [then] on the queue. With [keepResume] the resume data is
  /// kept in memory for the next start at the same byte.
  private func stopTasks(
    of id: String, reason: StopReason, keepResume: Bool, then: @escaping () -> Void
  ) {
    let record = journal[id]
    session.getAllTasks { tasks in
      self.queue.async {
        let mine = tasks.compactMap { $0 as? URLSessionDownloadTask }.filter {
          Self.key($0)?.id == id && ($0.state == .running || $0.state == .suspended)
        }
        if mine.isEmpty {
          then()
          return
        }
        let group = DispatchGroup()
        for task in mine {
          self.stopReasons[task.taskIdentifier] = reason
          group.enter()
          if keepResume, let record = record, Self.key(task)?.token == record.token {
            task.cancel(byProducingResumeData: { data in
              self.queue.async {
                if let data = data { self.keepResumeData(id, data, record) }
                group.leave()
              }
            })
          } else {
            task.cancel()
            group.leave()
          }
        }
        let deadline = DispatchTime.now() + TransferLimits.stopWaitSeconds
        DispatchQueue.global(qos: .utility).async {
          _ = group.wait(timeout: deadline)
          self.queue.async(execute: then)
        }
      }
    }
  }

  private func keepResumeData(_ id: String, _ data: Data, _ record: JournalRecord) {
    guard let key = record.resumeKey else { return }
    resumeData[id] = ResumeEntry(data: data, baseLength: record.baseLength, key: key, stored: Date())
    if resumeData.count > TransferLimits.maxResumeEntries,
      let oldest = resumeData.min(by: { $0.value.stored < $1.value.stored })?.key
    {
      resumeData.removeValue(forKey: oldest)
    }
    TransferLog.i("\(id): resume data kept in memory (\(data.count) bytes)")
  }

  /// Stops [task] for a policy reason; its completion fails the transfer.
  private func stop(_ task: URLSessionTask, kind: String, detail: String) {
    if stopReasons[task.taskIdentifier] != nil { return }
    stopReasons[task.taskIdentifier] = .policy(kind: kind, detail: detail)
    task.cancel()
  }

  // MARK: - Results

  private func announceRestart(_ id: String) {
    if restartAnnounced.contains(id) { return }
    restartAnnounced.insert(id)
    progressMarks.removeValue(forKey: id)
    TransferLog.i("\(id): restarted from zero")
    if delivers(id) { emit(["id": id, "type": "restarted"]) }
  }

  private func deliverCompleted(_ record: JournalRecord, bytes: Int64) {
    let id = record.id
    TransferLog.i("\(id): completed, \(bytes) bytes")
    if delivers(id) && current[id] == record.token {
      forget(id)
      journal.remove(id)
      emit(["id": id, "type": "completed", "bytes": NSNumber(value: bytes)])
    } else {
      var r = record
      r.state = .finished
      r.bytes = bytes
      journal.put(r)
      TransferLog.i("\(id): kept for the next launch (finished)")
    }
    holdFinaliseTime()
  }

  private func deliverFailure(
    id: String, token: String, record: JournalRecord?, kind: String, detail: String
  ) {
    TransferLog.i("\(id): failed: \(kind) (\(detail))")
    try? FileManager.default.removeItem(at: journal.segmentFile(id))
    if kind == "tooMuchData", let (entryId, ordinal) = splitTransferId(id),
      let part = try? StagingDirectory.current().partFile(entryId: entryId, ordinal: ordinal)
    {
      try? FileManager.default.removeItem(at: part)
    }
    if delivers(id) && current[id] == token {
      forget(id)
      journal.remove(id)
      emit(["id": id, "type": "failed", "kind": kind, "detail": detail])
    } else if var r = record, r.token == token {
      r.state = .failed
      r.kind = kind
      r.detail = detail
      journal.put(r)
      TransferLog.i("\(id): kept for the next launch (failed)")
    }
  }

  /// A short background task after a file finished, so Dart can verify it
  /// while the app is still awake (design D13); ended by the system's
  /// expiry or after [TransferLimits.finaliseSeconds].
  private func holdFinaliseTime() {
    DispatchQueue.main.async {
      if self.finaliseTask != .invalid { return }
      self.finaliseTask = UIApplication.shared.beginBackgroundTask(withName: "GolpoTransferFinalise") {
        self.endFinaliseTime()
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + TransferLimits.finaliseSeconds) {
        self.endFinaliseTime()
      }
    }
  }

  private func endFinaliseTime() {
    if finaliseTask == .invalid { return }
    UIApplication.shared.endBackgroundTask(finaliseTask)
    finaliseTask = .invalid
  }

  // MARK: - Settling a finished body

  /// Judges the body in the segment of [id] and moves it into the part
  /// file, or fails, retries or restarts the transfer. [task] is nil when
  /// a process that died left the segment (no request to retry with).
  private func settle(_ id: String, task: URLSessionTask?) {
    guard var record = journal[id], record.state == .segment else { return }
    let fm = FileManager.default
    let segment = journal.segmentFile(id)
    let segmentBytes = record.segmentBytes ?? Self.length(of: segment)
    guard let (entryId, ordinal) = splitTransferId(id),
      let part = try? StagingDirectory.current().partFile(entryId: entryId, ordinal: ordinal)
    else {
      deliverFailure(id: id, token: record.token, record: record, kind: "unknown", detail: "the part file path is not valid")
      return
    }
    // Every hop: checked from the metrics (HopAudit), or, when the system
    // reported none, the body must come from the vetted first host or a
    // redirect host this engine vetted. Residual: without metrics, a chain
    // the system followed unseen that ends back on the first host cannot be
    // told from a direct answer.
    if let refusal = record.hopRefusal {
      deliverFailure(id: id, token: record.token, record: record, kind: record.hopRefusalKind ?? "unsafeLink", detail: refusal)
      return
    }
    if record.hopsChecked != true {
      let final = record.finalHost.flatMap { HostRules.normalizeHostName($0) }
      let vetted = final == record.originHost || (final.map { record.vettedHosts.contains($0) } ?? false)
      if !vetted {
        TransferLog.i("\(id): no connection metrics and a redirect the engine did not see")
        deliverFailure(
          id: id, token: record.token, record: record, kind: "unsafeLink",
          detail: "a redirect the engine could not check")
        return
      }
    }
    let outcome = ResponseRules.judge(record, segmentBytes: segmentBytes)
    switch outcome {
    case .fail(let kind, let detail):
      deliverFailure(id: id, token: record.token, record: record, kind: kind, detail: detail)
      return
    case .retry(let kind, let detail, let after):
      try? fm.removeItem(at: segment)
      retry(record, task: task, resumeData: nil, kind: kind, detail: detail, retryAfter: after)
      return
    case .restart(let detail):
      try? fm.removeItem(at: segment)
      record.restarts += 1
      if record.restarts > TransferLimits.maxTransferRestarts {
        deliverFailure(id: id, token: record.token, record: record, kind: "server", detail: "restarted too often (\(detail))")
        return
      }
      do {
        try Self.truncate(part)
      } catch {
        let f = ResponseRules.fileFailure(error, "part file error")
        deliverFailure(id: id, token: record.token, record: record, kind: f.0, detail: f.1)
        return
      }
      TransferLog.i("\(id): restart from zero: \(detail)")
      restartAnnounced.remove(id)
      announceRestart(id)
      record.etag = nil
      record.lastModified = nil
      record.responseEtag = nil
      record.responseLastModified = nil
      retry(record, task: task, resumeData: nil, kind: "server", detail: detail, retryAfter: nil, countsAsRetry: false)
      return
    case .append, .replace:
      break
    }
    let append: Bool
    if case .append = outcome { append = true } else { append = false }
    if !append && record.baseLength > 0 {
      if !record.fromResumeData {
        record.restarts += 1
        if record.restarts > TransferLimits.maxTransferRestarts {
          deliverFailure(
            id: id, token: record.token, record: record, kind: "server", detail: "restarted too often (range ignored)")
          return
        }
      }
      announceRestart(id)
    }
    let base = append ? record.baseLength : 0
    let total = base + segmentBytes
    if total > record.limit {
      deliverFailure(
        id: id, token: record.token, record: record, kind: "tooMuchData",
        detail: "aborted at byte \(record.limit + 1) of a file declared as \(record.limit) bytes at most")
      return
    }
    do {
      try Self.merge(segment: segment, into: part, append: append, base: base)
    } catch {
      let f = ResponseRules.fileFailure(error, "part file error")
      deliverFailure(id: id, token: record.token, record: record, kind: f.0, detail: f.1)
      return
    }
    record.etag = record.responseEtag ?? (append ? record.etag : nil)
    record.lastModified = record.responseLastModified ?? (append ? record.lastModified : nil)
    let length = Self.length(of: part)
    TransferLog.i("\(id): body \(append ? "appended" : "in place"), part has \(length) bytes")
    if record.unknownSize {
      if let declared = record.declaredLength, declared >= 0, segmentBytes != declared {
        retry(record, task: task, resumeData: nil, kind: "network", detail: "body ended early", retryAfter: nil)
        return
      }
      if length == 0 {
        retry(record, task: task, resumeData: nil, kind: "network", detail: "empty body", retryAfter: nil)
        return
      }
      deliverCompleted(record, bytes: length)
      return
    }
    if length == record.expectedBytes {
      deliverCompleted(record, bytes: length)
    } else {
      retry(record, task: task, resumeData: nil, kind: "network", detail: "body ended early", retryAfter: nil)
    }
  }

  /// A new task for [record]: from [resumeData] when given, else from the
  /// finished task's original request (held by the system, headers and all)
  /// for the bytes the part file still lacks. Without either, the failure
  /// goes to Dart, which retries from the part file.
  private func retry(
    _ record: JournalRecord, task: URLSessionTask?, resumeData data: Data?, kind: String,
    detail: String, retryAfter: TimeInterval?, countsAsRetry: Bool = true
  ) {
    var r = record
    let id = r.id
    if countsAsRetry { r.retries += 1 }
    restartAnnounced.remove(id)
    guard let delay = countsAsRetry ? transferRetryDelay(retry: r.retries, retryAfter: retryAfter) : 0 else {
      deliverFailure(id: id, token: r.token, record: r, kind: kind, detail: detail)
      return
    }
    guard let (entryId, ordinal) = splitTransferId(id),
      let part = try? StagingDirectory.current().partFile(entryId: entryId, ordinal: ordinal)
    else {
      deliverFailure(id: id, token: r.token, record: r, kind: kind, detail: detail)
      return
    }
    let next: URLSessionDownloadTask
    if let data = data {
      next = session.downloadTask(withResumeData: data)
      r.fromResumeData = true
    } else {
      guard var request = task?.originalRequest else {
        deliverFailure(id: id, token: r.token, record: r, kind: kind, detail: detail)
        return
      }
      var length = Self.length(of: part)
      request.setValue(nil, forHTTPHeaderField: "Range")
      request.setValue(nil, forHTTPHeaderField: "If-Range")
      if length > 0 {
        if let ifRange = JournalRecord.ifRange(etag: r.etag, lastModified: r.lastModified) {
          request.setValue("bytes=\(length)-", forHTTPHeaderField: "Range")
          request.setValue(ifRange, forHTTPHeaderField: "If-Range")
        } else {
          try? Self.truncate(part)
          length = 0
          announceRestart(id)
        }
      }
      r.baseLength = length
      r.resuming = length > 0
      r.fromResumeData = false
      next = session.downloadTask(with: request)
    }
    next.taskDescription = "\(id)|\(r.token)"
    next.countOfBytesClientExpectsToSend = 2048
    next.countOfBytesClientExpectsToReceive = max(0, r.limit - r.baseLength)
    if delay > 0 { next.earliestBeginDate = Date().addingTimeInterval(delay) }
    r.state = .running
    r.clearResponse()
    journal.put(r)
    next.resume()
    TransferLog.i("\(id): retry \(r.retries) in \(Int(delay))s: \(kind) (\(detail))")
  }

  // MARK: - Files

  static func length(of url: URL) -> Int64 {
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber
    return size?.int64Value ?? 0
  }

  static func truncate(_ part: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
    if fm.fileExists(atPath: part.path) {
      let handle = try FileHandle(forWritingTo: part)
      defer { try? handle.close() }
      try handle.truncate(atOffset: 0)
    } else {
      fm.createFile(atPath: part.path, contents: nil)
    }
  }

  /// Appends [segment] to [part] at [base] (truncating anything after it)
  /// or puts it in place of [part], then deletes the segment. An append
  /// interrupted half way leaves a correct prefix: the part file's length
  /// stays the truth.
  static func merge(segment: URL, into part: URL, append: Bool, base: Int64) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
    let background = UIApplication.shared.beginBackgroundTask(withName: "GolpoTransferMerge", expirationHandler: nil)
    defer {
      if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
    }
    if !append {
      if fm.fileExists(atPath: part.path) {
        _ = try fm.replaceItemAt(part, withItemAt: segment)
      } else {
        try fm.moveItem(at: segment, to: part)
      }
      return
    }
    if !fm.fileExists(atPath: part.path) { fm.createFile(atPath: part.path, contents: nil) }
    let out = try FileHandle(forWritingTo: part)
    defer { try? out.close() }
    try out.truncate(atOffset: UInt64(base))
    try out.seekToEnd()
    let input = try FileHandle(forReadingFrom: segment)
    defer { try? input.close() }
    while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
      try out.write(contentsOf: chunk)
    }
    try out.synchronize()
    try fm.removeItem(at: segment)
  }

  // MARK: - Helpers

  /// `(id, token)` of a task this engine made.
  static func key(_ task: URLSessionTask) -> (id: String, token: String)? {
    guard let d = task.taskDescription else { return nil }
    let parts = d.split(separator: "|", omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }
    let id = String(parts[0])
    if id != SelfTestHandler.id && splitTransferId(id) == nil { return nil }
    return (id, String(parts[1]))
  }

  private func record(of task: URLSessionTask) -> JournalRecord? {
    guard let (id, token) = Self.key(task), let r = journal[id], r.token == token else { return nil }
    return r
  }

  private static func idText(_ args: [String: Any]) -> String {
    if let id = args["id"] as? String, splitTransferId(id) != nil { return id }
    return "(no valid id)"
  }

  static func sha256(_ text: String) -> String { TransferSpec.sha256Hex(text) }

}

// MARK: - URLSession delegate

extension BackgroundTransferEngine: URLSessionDownloadDelegate {
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    if Self.key(downloadTask)?.id == SelfTestHandler.id { return }
    guard let record = record(of: downloadTask) else {
      cancelStale(downloadTask)
      return
    }
    if stopReasons[downloadTask.taskIdentifier] != nil { return }
    let id = record.id
    let http = downloadTask.response as? HTTPURLResponse
    let status = http?.statusCode ?? 0
    var base = record.baseLength
    if record.resuming && !record.fromResumeData && status == 200 {
      base = 0
      announceRestart(id)
    }
    if totalBytesWritten > record.limit - base {
      TransferLog.i("\(id): more bytes than declared, stopped")
      stop(
        downloadTask, kind: "tooMuchData",
        detail: "aborted at byte \(record.limit + 1) of a file declared as \(record.limit) bytes at most")
      return
    }
    if record.unknownSize && totalBytesExpectedToWrite > 0 && base + totalBytesExpectedToWrite > record.limit {
      stop(
        downloadTask, kind: "tooMuchData",
        detail: "declared \(totalBytesExpectedToWrite) bytes, over the \(record.limit) byte cap")
      return
    }
    guard status == 200 || status == 206, delivers(id), current[id] == record.token else { return }
    let bytes = base + totalBytesWritten
    let now = Date()
    if let mark = progressMarks[id], bytes - mark.bytes < TransferLimits.progressBytes,
      now.timeIntervalSince(mark.at) < TransferLimits.progressIntervalSeconds
    {
      return
    }
    progressMarks[id] = (now, bytes)
    var event: [String: Any] = ["id": id, "type": "progress", "bytesDone": NSNumber(value: bytes)]
    if let e = HeaderRules.validator(http?.value(forHTTPHeaderField: "ETag")) { event["etag"] = e }
    if let l = HeaderRules.validator(http?.value(forHTTPHeaderField: "Last-Modified")) { event["lastModified"] = l }
    emit(event)
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
  ) {
    if Self.key(downloadTask)?.id == SelfTestHandler.id {
      selfTestHandler?.finished(downloadTask, location: location)
      return
    }
    // The system deletes [location] when this returns: the body is moved
    // now, everything else waits for the task's completion.
    guard var record = record(of: downloadTask) else {
      TransferLog.i("engine: a body of a stale task, dropped")
      return
    }
    if stopReasons[downloadTask.taskIdentifier] != nil { return }
    let id = record.id
    let http = downloadTask.response as? HTTPURLResponse
    record.status = http?.statusCode
    record.finalHost = downloadTask.response?.url?.host
    record.responseEtag = HeaderRules.validator(http?.value(forHTTPHeaderField: "ETag"))
    record.responseLastModified = HeaderRules.validator(http?.value(forHTTPHeaderField: "Last-Modified"))
    record.contentRangeStart = ResponseRules.contentRangeStart(http?.value(forHTTPHeaderField: "Content-Range"))
    record.declaredLength = (http?.expectedContentLength ?? -1) >= 0 ? http?.expectedContentLength : nil
    record.retryAfter = ResponseRules.retryAfterSeconds(http?.value(forHTTPHeaderField: "Retry-After"))
    let fm = FileManager.default
    let segment = journal.segmentFile(id)
    do {
      try journal.prepare()
      try? fm.removeItem(at: segment)
      try fm.moveItem(at: location, to: segment)
      try? fm.setAttributes(
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: segment.path)
      record.segmentBytes = Self.length(of: segment)
      record.state = .segment
      journal.put(record)
      TransferLog.i(
        "\(id): body of \(record.segmentBytes ?? 0) bytes kept, HTTP \(record.status ?? 0) from \(record.finalHost ?? "?")"
      )
    } catch {
      let f = ResponseRules.fileFailure(error, "the downloaded file could not be kept")
      stopReasons[downloadTask.taskIdentifier] = .policy(kind: f.0, detail: f.1)
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
    if Self.key(task)?.id == SelfTestHandler.id {
      selfTestHandler?.metrics(task, metrics)
      return
    }
    guard var record = record(of: task) else { return }
    let verdict = HopAudit.judge(metrics, record: record)
    record.hopsChecked = verdict.checked
    record.hopRefusal = verdict.refusal
    record.hopRefusalKind = verdict.kind
    journal.put(record)
    TransferLog.i("\(record.id): hops from metrics: \(verdict.summary)")
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if Self.key(task)?.id == SelfTestHandler.id {
      selfTestHandler?.completed(task, error: error)
      return
    }
    guard let (id, token) = Self.key(task) else { return }
    progressMarks.removeValue(forKey: id)
    if let reason = stopReasons.removeValue(forKey: task.taskIdentifier) {
      if case .policy(let kind, let detail) = reason {
        let own = journal[id].flatMap { $0.token == token ? $0 : nil }
        deliverFailure(id: id, token: token, record: own, kind: kind, detail: detail)
      }
      return
    }
    guard let record = journal[id], record.token == token else {
      TransferLog.i("\(id): a stale task ended")
      return
    }
    if let error = error {
      failed(record, task: task, error: error)
      return
    }
    if record.state == .segment {
      settle(id, task: task)
    } else {
      deliverFailure(id: id, token: token, record: record, kind: "unknown", detail: "the task ended without a body")
    }
  }

  /// A task that ended with [error] the engine did not cause.
  private func failed(_ record: JournalRecord, task: URLSessionTask, error: Error) {
    let ns = error as NSError
    let data = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
    let id = record.id
    TransferLog.i("\(id): task ended: \(TransferLog.describe(error))")
    if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
      // Not cancelled by the engine: by the system.
      let reason = ns.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] as? Int
      let detail: String
      switch reason {
      case NSURLErrorCancelledReasonUserForceQuitApplication: detail = "the user force-quit the app"
      case NSURLErrorCancelledReasonBackgroundUpdatesDisabled: detail = "Background App Refresh is off"
      case NSURLErrorCancelledReasonInsufficientSystemResources: detail = "the system stopped it to save resources"
      default: detail = "the system cancelled the transfer"
      }
      if let data = data { keepResumeData(id, data, record) }
      deliverFailure(id: id, token: record.token, record: record, kind: "network", detail: detail)
      return
    }
    let (kind, detail, transient) = ResponseRules.classify(ns)
    if transient {
      retry(record, task: task, resumeData: data, kind: kind, detail: detail, retryAfter: nil)
    } else {
      deliverFailure(id: id, token: record.token, record: record, kind: kind, detail: detail)
    }
  }

  private func cancelStale(_ task: URLSessionTask) {
    if stopReasons[task.taskIdentifier] != nil { return }
    TransferLog.i("engine: a task without a journal record, cancelled")
    stopReasons[task.taskIdentifier] = .stale
    task.cancel()
  }

  // MARK: Redirects (called only while the app runs; see HopAudit)

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    if Self.key(task)?.id == SelfTestHandler.id {
      selfTestHandler?.redirect(task, request, completionHandler)
      return
    }
    guard var record = record(of: task) else {
      cancelStale(task)
      completionHandler(nil)
      return
    }
    let id = record.id
    record.redirects += 1
    let hop = record.redirects
    if hop > TransferLimits.maxTransferRedirects {
      journal.put(record)
      stop(task, kind: "unknown", detail: "too many redirects")
      completionHandler(nil)
      return
    }
    guard let allowlist = Allowlist.parse(record.allowlist), let url = request.url else {
      stop(task, kind: "unknown", detail: "bad redirect")
      completionHandler(nil)
      return
    }
    let target: CheckedTarget
    switch UrlRules.check(url.absoluteString, allowlist: allowlist) {
    case .refused(let reason):
      TransferLog.i("\(id): hop \(hop) to \(url.host ?? "?") refused, \(reason)")
      journal.put(record)
      stop(task, kind: "unsafeLink", detail: reason)
      completionHandler(nil)
      return
    case .allowed(let t):
      target = t
    }
    journal.put(record)
    PreResolver.vet(
      host: target.host, exemption: allowlist.exemption(record.addressExemption, for: target.host),
      queue: queue
    ) { vetting in
      switch vetting {
      case .refused(let reason):
        TransferLog.i("\(id): hop \(hop) to \(target.host) refused, \(reason)")
        self.stop(task, kind: "unsafeLink", detail: reason)
        completionHandler(nil)
      case .lookupFailed(let detail):
        TransferLog.i("\(id): hop \(hop) to \(target.host): \(detail)")
        self.stop(task, kind: "network", detail: detail)
        completionHandler(nil)
      case .allowed(let count):
        var next = URLRequest(
          url: target.url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
          timeoutInterval: request.timeoutInterval)
        next.httpMethod = "GET"
        next.httpShouldHandleCookies = false
        next.allowsCellularAccess = request.allowsCellularAccess
        next.allowsExpensiveNetworkAccess = request.allowsExpensiveNetworkAccess
        next.allowsConstrainedNetworkAccess = request.allowsConstrainedNetworkAccess
        // The engine's own headers always; descriptor headers only back to
        // the descriptor's own host (URLSession copies every header of the
        // previous request into the proposed one, so it is built anew).
        let sameOrigin = target.host == record.originHost
        for (name, value) in task.originalRequest?.allHTTPHeaderFields ?? [:] {
          let lower = name.lowercased()
          if HeaderRules.own.contains(lower) || (sameOrigin && record.headerNames.contains(lower)) {
            next.setValue(value, forHTTPHeaderField: name)
          }
        }
        if var r = self.journal[id], r.token == record.token {
          r.vettedHosts.append(target.host)
          self.journal.put(r)
        }
        TransferLog.i(
          "\(id): hop \(hop) to \(target.host) allowed, \(count) address(es)"
            + (sameOrigin ? "" : ", descriptor headers dropped"))
        completionHandler(next)
      }
    }
  }

  // MARK: Trust and credentials

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    Self.answer(challenge, completionHandler)
  }

  func urlSession(
    _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    Self.answer(challenge, completionHandler)
  }

  /// Default trust evaluation for the server; no credential for anything
  /// else (HTTP auth, client certificates): the answer is then the server's
  /// 401 or a failed handshake.
  private static func answer(
    _ challenge: URLAuthenticationChallenge,
    _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
      completionHandler(.performDefaultHandling, nil)
    } else {
      completionHandler(.rejectProtectionSpace, nil)
    }
  }

  func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
    if let (id, _) = Self.key(task) { TransferLog.i("\(id): waiting for an allowed network") }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    TransferLog.i("engine: background events delivered")
    DispatchQueue.main.async {
      let done = self.eventsFinished
      self.eventsFinished = nil
      done?()
    }
  }
}
