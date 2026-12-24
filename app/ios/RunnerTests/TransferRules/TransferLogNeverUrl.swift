import Foundation

// DBR-207 (add-librivox-debrid design D10): no `GolpoTransfer` line shows a
// download link's query. A TorBox link carries the listener's key as
// `?token=`.
//
// What runs here, on the Mac: every Foundation-only builder whose output
// becomes part of a line (`UrlRules.check` refusals, `HopAudit.judge`
// summaries and refusals, `ResponseRules.judge` and `classify` details,
// `TransferLog.describe`, `clean` and `short`) is fed a link that carries a
// sentinel, through success (also after a same-domain redirect), a 403, a
// refused redirect whose URL carries the token, and failures whose errors
// hold the link in `userInfo` and in their description. Each result goes
// into the engine's own line templates (copied from
// `BackgroundTransferEngine.swift`) and through `TransferLog.i` with the
// sink installed. Once with the allowlist the manager gives a secret-bearing
// file (narrowed, "registered") and once with the plugin's whole list ("not
// registered"): the native engine never sees the secret registry.
//
// What cannot run here: `BackgroundTransferEngine` and `TransferSelfTest`
// themselves (they need UIKit, Flutter and a URLSession background session).
// Their lines are pinned by source instead: every value interpolated into a
// `TransferLog.i` call of `Runner/Downloads/*.swift` must be in a reviewed
// list, so a new `\(url)` fails this check until someone reviews it. That
// the system's own logging (CFNetwork) never prints the URL is Apple's, and
// is checked only on the owner's device (design D14 step 6, logcat's twin).
//
// Controls: the scan finds every form of the sentinels in a line made to
// print the link, and the source check refuses a line that interpolates it.

/// Runs the checks; [expect] is the harness's; [appDir] is `app/`.
func checkTransferLogNeverShowsAUrl(appDir: URL, expect: (Bool, @autoclosure () -> String) -> Void) {
  let sentinels = ["SENTINEL-7f3a", "TEST KEY/b+c=9&x?y"]
  var unreserved = CharacterSet.alphanumerics
  unreserved.insert(charactersIn: "-._~")
  func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved)! }

  func forms(_ s: String) -> [String: String] {
    let bytes = Array(s.utf8)
    let hex = bytes.map { String(format: "%02x", $0) }.joined()
    let percent = enc(s)
    var formEncoded = s.addingPercentEncoding(withAllowedCharacters: unreserved.union(CharacterSet(charactersIn: " ")))!
    formEncoded = formEncoded.replacingOccurrences(of: " ", with: "+")
    var out: [String: String] = [
      "raw": s, "percent": percent, "form": formEncoded, "hex": hex, "HEX": hex.uppercased(),
      "percent-lower": percent.lowercasedEscapes(),
    ]
    for k in 0..<3 {
      let padded = [UInt8](repeating: 0x41, count: k) + bytes
      let start = (k * 8 + 5) / 6
      let end = (padded.count * 8) / 6
      let std = Data(padded).base64EncodedString()
      let url = std.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      out["base64+\(k)"] = String(Array(std)[start..<end])
      out["base64url+\(k)"] = String(Array(url)[start..<end])
    }
    return out
  }
  func find(_ text: String) -> [String] {
    var hits: [String] = []
    for s in sentinels {
      for (name, value) in forms(s).sorted(by: { $0.key < $1.key }) where value.count >= 6 && text.contains(value) {
        hits.append("\(s)/\(name)")
      }
    }
    return hits
  }
  func link(_ host: String, _ s: String) -> String { "https://\(host)/dl/f1.mp3?token=\(enc(s))&file_id=1" }

  var lines: [String] = []
  let saved = TransferLog.sink
  TransferLog.sink = { lines.append($0) }
  defer { TransferLog.sink = saved }

  let narrowed = ["*.weur.tb-cdn.st"]
  let whole = ["librivox.org", "archive.org", "*.archive.org", "*.energycdn.com", "*.weur.tb-cdn.st"]
  let id = "entry-1/0"

  for s in sentinels {
    for (name, list) in [("registered", narrowed), ("not registered", whole)] {
      lines.removeAll()
      let origin = link("nexus-1.weur.tb-cdn.st", s)
      expect(!find(origin).isEmpty, "control: the link carries the sentinel")
      let allowlist = Allowlist.parse(list)!
      var record = JournalRecord(
        id: id, token: "t1", state: .running, baseLength: 0, expectedBytes: 10, limit: 10,
        unknownSize: false, resuming: false, fromResumeData: false, etag: nil,
        originHost: "nexus-1.weur.tb-cdn.st", allowlist: list, headerNames: [], resumeKey: nil)

      // Start: the first hop as the engine vets it.
      switch UrlRules.check(origin, allowlist: allowlist) {
      case .allowed(let target):
        TransferLog.i("\(id): start, part has 0 of 10 bytes")
        TransferLog.i("\(id): hop 0 to \(target.host) pre-resolved, 1 public address(es)")
        TransferLog.i("\(id): body in place, part has 10 bytes (\(TransferLog.short(target.url)))")
      case .refused(let reason):
        expect(false, "the origin link is allowed (\(name)): \(reason)")
      }

      // Success after a same-domain redirect.
      let ok = HopAudit.judge(
        hops: [
          HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 302),
          HopFact(url: link("nexus-2.weur.tb-cdn.st", s), remoteAddress: "93.184.216.34", headerNames: [], status: 200),
        ], record: record)
      expect(ok.refusal == nil, "a same-domain redirect passes (\(name)): \(ok)")
      TransferLog.i("\(record.id): hops from metrics: \(ok.summary)")
      record.status = 200
      if case .replace = ResponseRules.judge(record, segmentBytes: 10) {
        TransferLog.i("\(id): completed, 10 bytes")
      } else {
        expect(false, "a 200 replaces the part file")
      }

      // A 403.
      record.status = 403
      if case .fail(let kind, let detail) = ResponseRules.judge(record, segmentBytes: 0) {
        expect(kind == "linkRejected", "a 403 is linkRejected")
        TransferLog.i("\(id): failed: \(kind) (\(detail))")
      } else {
        expect(false, "a 403 fails")
      }

      // A refused redirect whose target carries the token.
      let off = list == narrowed ? "archive.org" : "off-list.example"
      switch UrlRules.check(link(off, s), allowlist: allowlist) {
      case .refused(let reason):
        TransferLog.i("\(id): hop 1 to \(off) refused, \(reason)")
        TransferLog.i("\(id): failed: unsafeLink (\(reason))")
      case .allowed:
        expect(false, "the redirect to \(off) is refused (\(name))")
      }
      let refused = HopAudit.judge(
        hops: [
          HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 302),
          HopFact(url: link(off, s), remoteAddress: "93.184.216.34", headerNames: [], status: 200),
        ], record: record)
      expect(refused.refusal != nil, "the audit refuses the off-list hop (\(name))")
      TransferLog.i("\(record.id): hops from metrics: \(refused.summary)")
      TransferLog.i("\(id): failed: \(refused.kind ?? "") (\(refused.refusal ?? ""))")

      // Failures whose errors hold the link.
      let url = URL(string: origin)!
      // `NSURLErrorFailingURLStringErrorKey` (deprecated name, same key).
      let failingString = "NSErrorFailingURLStringKey"
      for code in [NSURLErrorCannotConnectToHost, NSURLErrorTimedOut, NSURLErrorServerCertificateUntrusted, -9999] {
        let underlying = NSError(
          domain: "kCFErrorDomainCFNetwork", code: 310,
          userInfo: [failingString: origin, NSLocalizedDescriptionKey: "failed for \(origin)"])
        let error = NSError(
          domain: NSURLErrorDomain, code: code,
          userInfo: [
            NSURLErrorFailingURLErrorKey: url, failingString: origin,
            NSLocalizedDescriptionKey: "The request to \(origin) failed (token=\(s))",
            NSUnderlyingErrorKey: underlying,
          ])
        expect(!find("\(error)").isEmpty, "control: the error itself holds the link")
        let (kind, detail, transient) = ResponseRules.classify(error)
        if transient {
          TransferLog.i("\(id): retry 1 in 2s: \(kind) (\(detail))")
        }
        TransferLog.i("\(id): failed: \(kind) (\(detail))")
        TransferLog.i("\(id): task ended: \(TransferLog.describe(error))")
        TransferLog.i("start \(id): refused, \(TransferLog.describe(error))")
        for text in [error.localizedDescription, origin, "token=\(s)", "?token=\(enc(s))", "key: \(s)"] {
          TransferLog.i("\(id): \(TransferLog.clean(text))")
        }
      }
      let (fileKind, fileDetail) = ResponseRules.fileFailure(
        NSError(domain: NSCocoaErrorDomain, code: 513, userInfo: [NSURLErrorFailingURLErrorKey: url]), "part file error")
      TransferLog.i("\(id): failed: \(fileKind) (\(fileDetail))")

      expect(lines.count > 20, "the flows logged (\(name)): \(lines.count)")
      for line in lines {
        expect(find(line).isEmpty, "no sentinel in a GolpoTransfer line (\(name)): \(line) \(find(line))")
      }
    }
  }

  // Control: a line that prints the link is caught, in every form.
  lines.removeAll()
  for s in sentinels {
    TransferLog.i("\(id): GET \(link("nexus-1.weur.tb-cdn.st", s))")
    for (_, value) in forms(s) { TransferLog.i("x \(value) y") }
  }
  let caught = Set(lines.flatMap(find))
  for s in sentinels {
    for (form, value) in forms(s) where value.count >= 6 {
      expect(caught.contains("\(s)/\(form)"), "control: the scan finds \(s) as \(form)")
    }
  }

  // The source: every value interpolated into a GolpoTransfer line.
  let reviewed: Set<String> = [
    "id", "record.id", "kind", "detail", "reason", "target.host", "bytes", "length", "spec.expectedBytes",
    "line", "stage", "host", "address", "i", "data.count", "r.retries", "Int(delay)", "verdict.summary",
    "count", "e.message", "Self.idText(args)", "TransferLog.describe(error)", "self.journal.records.count",
    "append ? \"appended\" : \"in place\"", "url == nil ? \"no url\" : \"with a url\"", "spellings",
    "TransferLog.short(URL(fileURLWithPath: staging.root))", "hop", "url.host ?? \"?\"",
    "record.finalHost ?? \"?\"", "record.segmentBytes ?? 0", "record.status ?? 0",
    // `recovered:` lists ids and states of the journal's records.
    "$0[\"id\"]!", "$0[\"state\"]!",
    // The self-test's file protection class and backup exclusion flag.
    "protection?.rawValue ?? \"none (simulator)\"", "protection?.rawValue ?? \"none\"", "excluded ?? false",
  ]
  let dir = appDir.appendingPathComponent("ios/Runner/Downloads")
  let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
  var calls = 0
  var unreviewed: [String] = []
  for file in files {
    guard let source = try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8) else { continue }
    for args in logCalls(source, names: ["TransferLog.i(", "pass(", "fail("]) {
      calls += 1
      for v in interpolations(args) where !reviewed.contains(v) { unreviewed.append("\(file): \\(\(v))") }
    }
  }
  expect(calls > 40, "found the GolpoTransfer calls (\(calls))")
  expect(unreviewed.isEmpty, "every value in a GolpoTransfer line is a reviewed one: \(unreviewed)")
  let bad = interpolations(logCalls("TransferLog.i(\"\\(id): GET \\(spec.url)\")", names: ["TransferLog.i("]).first ?? "")
  expect(bad == ["id", "spec.url"] && !reviewed.contains("spec.url"), "control: a line with the link is refused: \(bad)")
}

/// The argument text of every call to one of [names] (balanced parentheses).
private func logCalls(_ source: String, names: [String]) -> [String] {
  let chars = Array(source)
  var out: [String] = []
  for name in names {
    let n = Array(name)
    var i = 0
    while i + n.count <= chars.count {
      if Array(chars[i..<(i + n.count)]) == n
        && (i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber || chars[i - 1] == "." || chars[i - 1] == "_"))
      {
        var depth = 1
        var j = i + n.count
        while j < chars.count && depth > 0 {
          if chars[j] == "(" { depth += 1 } else if chars[j] == ")" { depth -= 1 }
          j += 1
        }
        out.append(String(chars[(i + n.count)..<(j - 1)]))
        i = j
      } else {
        i += 1
      }
    }
  }
  return out
}

/// Every `\( ... )` of [text], balanced.
private func interpolations(_ text: String) -> [String] {
  let chars = Array(text)
  var out: [String] = []
  var i = 0
  while i + 1 < chars.count {
    if chars[i] == "\\" && chars[i + 1] == "(" {
      var depth = 1
      var j = i + 2
      while j < chars.count && depth > 0 {
        if chars[j] == "(" { depth += 1 } else if chars[j] == ")" { depth -= 1 }
        j += 1
      }
      out.append(String(chars[(i + 2)..<(j - 1)]))
      i = j
    } else {
      i += 1
    }
  }
  return out
}

extension String {
  /// `%2F` written as `%2f` (percent escapes in lower case).
  fileprivate func lowercasedEscapes() -> String {
    var out = ""
    var chars = Array(self)[...]
    while let c = chars.first {
      if c == "%" && chars.count >= 3 {
        out += "%" + String(chars.dropFirst().prefix(2)).lowercased()
        chars = chars.dropFirst(3)
      } else {
        out.append(c)
        chars = chars.dropFirst()
      }
    }
    return out
  }
}
