import Foundation

/// A debug-only self-test of the iOS transfer engine, stage by stage, for
/// a simulator or device run without UI (the twin of Android's
/// `TransferSelfTest.kt`). Inert in release builds, and in debug builds
/// unless asked for, by launch arguments:
///
/// ```
/// # simulator (after `flutter run` or `xcrun simctl install booted <app>`):
/// xcrun simctl launch --console booted me.nafiulis.golpo \
///   -GolpoTransferSelfTest 'https://archive.org/download/<item>/<file>.mp3' \
///   -GolpoTransferSelfTestAllow 'archive.org,*.archive.org,*.us.archive.org'
/// # device (Xcode 15+): the same arguments after `--`:
/// xcrun devicectl device process launch --device <udid> me.nafiulis.golpo -- \
///   -GolpoTransferSelfTest 'https://...' -GolpoTransferSelfTestAllow '...'
/// ```
///
/// or by a file `Library/Application Support/golpo-transfer-selftest` with
/// `url=` and `allow=` lines (renamed to `.done` when read). `allow` values
/// are allowlist patterns in normal form. Read the result with
/// `log stream --predicate 'category == "GolpoTransfer"'` (simulator:
/// `xcrun simctl spawn booted log stream ...`; device: Console.app). Each
/// stage logs `SELFTEST <stage>: PASS|FAIL ...`:
/// `paths` (the part file as path_provider spells it, and the `/private`
/// spelling, are accepted; a traversal is not), `journal` (written and
/// read back, protection class C, excluded from backup), `session` (the
/// background configuration: no cache, no cookies, no credentials, launch
/// events on), `rules` (a few fixed vectors), and with a URL: `dns` (URL
/// rules and pre-resolution of its host), `redirect <n>` (when the system
/// asks the delegate), `metrics` (every hop and connected address), `get`
/// (a background download of the first KiB, `Range: bytes=0-1023`).
final class SelfTestHandler {
  static let id = "selftest"
  static let trigger = "golpo-transfer-selftest"

  private let allowlist: Allowlist
  private var redirectsSeen = 0

  private init(allowlist: Allowlist) { self.allowlist = allowlist }

  private static func pass(_ stage: String, _ detail: String = "") {
    TransferLog.i("SELFTEST \(stage): PASS \(detail)".trimmingCharacters(in: .whitespaces))
  }

  private static func fail(_ stage: String, _ detail: String) {
    TransferLog.i("SELFTEST \(stage): FAIL \(detail)")
  }

  /// Runs the self-test when a debug build was asked for it.
  static func runIfRequested(_ engine: BackgroundTransferEngine) {
    #if DEBUG
      var url = UserDefaults.standard.string(forKey: "GolpoTransferSelfTest")
      var allow =
        UserDefaults.standard.string(forKey: "GolpoTransferSelfTestAllow")?
        .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
      let fm = FileManager.default
      let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      if url == nil, let support = support {
        let file = support.appendingPathComponent(trigger)
        if let text = try? String(contentsOf: file, encoding: .utf8) {
          try? fm.moveItem(at: file, to: support.appendingPathComponent(trigger + ".done"))
          for line in text.split(separator: "\n").map(String.init) {
            if line.hasPrefix("url=") { url = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("allow=") { allow.append(String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)) }
          }
        } else if UserDefaults.standard.string(forKey: "GolpoTransferSelfTest") == nil {
          return
        }
      }
      engine.queue.async { run(engine, url: url, allow: allow) }
    #endif
  }

  private static func run(_ engine: BackgroundTransferEngine, url: String?, allow: [String]) {
    TransferLog.i("SELFTEST begin (\(url == nil ? "no url" : "with a url"))")
    // 1. Paths: the part file as Dart spells it, and the other spelling.
    do {
      let staging = try StagingDirectory.current()
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      let dart = support.appendingPathComponent("Downloads/selftest/0.part").path
      _ = try staging.checkClaimed(dart, entryId: "selftest", ordinal: 0)
      // On a device path_provider spells the container `/var/mobile/...`,
      // realpath `/private/var/mobile/...`: both must be accepted.
      var spellings = "one spelling"
      if dart.hasPrefix("/var/") || dart.hasPrefix("/private/var/") {
        let other = dart.hasPrefix("/private/") ? String(dart.dropFirst(8)) : "/private" + dart
        _ = try staging.checkClaimed(other, entryId: "selftest", ordinal: 0)
        spellings = "both spellings"
      }
      if (try? staging.checkClaimed(dart + "/../../../golpo_library.sqlite", entryId: "selftest", ordinal: 0)) != nil {
        fail("paths", "a traversal was accepted")
        return
      }
      pass("paths", "\(spellings), root \(TransferLog.short(URL(fileURLWithPath: staging.root)))")
    } catch let e as InvalidTransferSpec {
      fail("paths", e.message)
      return
    } catch {
      fail("paths", TransferLog.describe(error))
      return
    }
    // 2. Journal: written, read back, class C, excluded from backup.
    do {
      let probe = TransferJournal(
        directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("GolpoTransfer-selftest", isDirectory: true))
      probe.put(
        JournalRecord(
          id: "selftest/0", token: "t", state: .finished, baseLength: 0, expectedBytes: 1, limit: 1,
          unknownSize: false, resuming: false, fromResumeData: false, originHost: "example.org",
          allowlist: ["example.org"], headerNames: []))
      let again = TransferJournal(directory: probe.directory)
      let attributes = try FileManager.default.attributesOfItem(atPath: probe.file.path)
      let protection = attributes[.protectionKey] as? FileProtectionType
      let excluded = try probe.directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
      try? FileManager.default.removeItem(at: probe.directory)
      guard again["selftest/0"]?.state == .finished else {
        fail("journal", "not read back")
        return
      }
      #if targetEnvironment(simulator)
        let protectionOk = true
      #else
        let protectionOk = protection == .completeUntilFirstUserAuthentication
      #endif
      guard protectionOk, excluded == true else {
        fail("journal", "protection \(protection?.rawValue ?? "none"), excluded \(excluded ?? false)")
        return
      }
      pass("journal", "protection \(protection?.rawValue ?? "none (simulator)")")
    } catch {
      fail("journal", TransferLog.describe(error))
      return
    }
    // 3. Session configuration.
    let c = engine.session.configuration
    if c.identifier == BackgroundTransferEngine.sessionIdentifier && c.sessionSendsLaunchEvents
      && !c.isDiscretionary && c.urlCache == nil && c.httpCookieStorage == nil && !c.httpShouldSetCookies
      && c.urlCredentialStorage == nil
    {
      pass("session")
    } else {
      fail("session", "the background configuration is not the engine's")
    }
    // 4. A few fixed rules.
    let list = Allowlist.parse(["librivox.org", "*.archive.org"])!
    let rulesOk =
      list.allowsHost("LibriVox.ORG.") && !list.allowsHost("evillibrivox.org")
      && !list.allowsHost("archive.org") && AddressRules.classify(text: "10.0.0.1") == .private
      && AddressRules.classify(text: "::ffff:127.0.0.1") == .loopback
      && AddressRules.classify(text: "100.64.0.1") == .sharedAddressSpace
      && { if case .refused = UrlRules.check("http://librivox.org/a", allowlist: list) { return true }; return false }()
    if rulesOk { pass("rules") } else { fail("rules", "a fixed vector gave the wrong answer") }
    guard let url = url else {
      TransferLog.i("SELFTEST end (no url: network stages skipped)")
      return
    }
    guard let allowlist = Allowlist.parse(allow.isEmpty ? ["example.org"] : allow) else {
      fail("allowlist", "allow values are not patterns in normal form")
      return
    }
    // 5. URL rules and pre-resolution.
    guard case .allowed(let target) = UrlRules.check(url, allowlist: allowlist) else {
      if case .refused(let reason) = UrlRules.check(url, allowlist: allowlist) { fail("dns", "url refused: \(reason)") }
      return
    }
    PreResolver.vet(host: target.host, queue: engine.queue) { vetting in
      switch vetting {
      case .refused(let reason), .lookupFailed(let reason):
        fail("dns", "\(target.host): \(reason)")
      case .allowed(let count):
        pass("dns", "\(target.host): \(count) public address(es)")
        // 6. A background download of the first KiB.
        let handler = SelfTestHandler(allowlist: allowlist)
        engine.selfTestHandler = handler
        var request = URLRequest(url: target.url)
        request.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let task = engine.session.downloadTask(with: request)
        task.taskDescription = "\(SelfTestHandler.id)|\(UUID().uuidString)"
        task.resume()
        TransferLog.i("SELFTEST get: background task made")
      }
    }
  }

  // MARK: - Delegate callbacks of the self-test task

  func redirect(_ task: URLSessionTask, _ request: URLRequest, _ done: @escaping (URLRequest?) -> Void) {
    redirectsSeen += 1
    guard let url = request.url, case .allowed(let t) = UrlRules.check(url.absoluteString, allowlist: allowlist),
      redirectsSeen <= TransferLimits.maxTransferRedirects
    else {
      Self.fail("redirect \(redirectsSeen)", "refused by the rules")
      done(nil)
      return
    }
    Self.pass("redirect \(redirectsSeen)", "\(t.host) (the delegate was asked)")
    done(request)
  }

  func metrics(_ task: URLSessionTask, _ metrics: URLSessionTaskMetrics) {
    for (i, t) in metrics.transactionMetrics.enumerated() {
      let host = t.request.url?.host ?? "?"
      let address = t.remoteAddress.map { AddressRules.classify(text: $0).rawValue } ?? "not reported"
      TransferLog.i("SELFTEST metrics: request \(i) to \(host), address \(address)")
    }
    Self.pass("metrics", "\(metrics.transactionMetrics.count) request(s), \(redirectsSeen) redirect(s) seen by the delegate")
  }

  func finished(_ task: URLSessionDownloadTask, location: URL) {
    let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
    let bytes = BackgroundTransferEngine.length(of: location)
    if status == 206 || status == 200 {
      Self.pass("get", "HTTP \(status), \(bytes) bytes from \(task.response?.url?.host ?? "?")")
    } else {
      Self.fail("get", "HTTP \(status)")
    }
  }

  func completed(_ task: URLSessionTask, error: Error?) {
    if let error = error { Self.fail("get", TransferLog.describe(error)) }
    TransferLog.i("SELFTEST end")
  }
}
