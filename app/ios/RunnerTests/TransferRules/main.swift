import Foundation

// The iOS transfer engine's Foundation-only rules, compiled for the Mac and
// run without a simulator (`make test-ios-rules`, script `run.sh` next to
// this file). Checks the shared security vectors
// (`app/test/platform/downloads/fixtures/transfer_security_vectors.json`,
// also read by `android_engine_test.dart`, `ios_engine_test.dart` and the
// Kotlin `SecurityVectorsTest`), the part-file containment with two
// spellings of one directory, the journal round trip and the after-the-fact
// hop audit, and the development hosts (DevHostChecks.swift; `run.sh` runs a
// DEBUG and a release compile). Exit status 0 when every check passes.

var failures: [String] = []
var checks = 0

func expect(_ ok: Bool, _ what: @autoclosure () -> String) {
  checks += 1
  if !ok { failures.append(what()) }
}

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
  print("usage: transfer-rules <transfer_security_vectors.json>")
  exit(2)
}
let data = try Data(contentsOf: URL(fileURLWithPath: arguments[1]))
let vectors = try JSONSerialization.jsonObject(with: data) as! [String: Any]

// MARK: Shared vectors

// The second pair is `*`, any public website: the matcher checks the host's
// shape itself.
for (patternsKey, hostsKey) in [("hostPatterns", "hosts"), ("anyHostPatterns", "anyHosts")] {
  let patterns = vectors[patternsKey] as! [String]
  expect(Allowlist.parse(patterns)?.patterns.map { $0.text } == patterns, "\(patternsKey) in normal form")
  let list = Allowlist.parse(patterns)!
  for v in vectors[hostsKey] as! [[String: Any]] {
    let host = v["host"] as! String
    let normalized = v["normalized"] as? String
    let got = HostRules.normalizeHostName(host)
    expect(got == normalized, "normalize \(host): Dart \(normalized ?? "nil"), Swift \(got ?? "nil")")
    let allowed = v["allowed"] as! Bool
    expect(list.allowsHost(host) == allowed, "\(patternsKey) allow \(host): Dart \(allowed)")
  }
}
for (patternsKey, urlsKey) in [("urlPatterns", "urls"), ("anyHostPatterns", "anyUrls")] {
  let patterns = vectors[patternsKey] as! [String]
  expect(Allowlist.parse(patterns)?.patterns.map { $0.text } == patterns, "\(patternsKey) in normal form")
  let list = Allowlist.parse(patterns)!
  for v in vectors[urlsKey] as! [[String: Any]] {
    let url = v["url"] as! String
    let dart = v["allowed"] as! Bool
    let native = v["native"] as? Bool ?? dart
    expect(!native || dart, "\(url): a native answer may only refuse more")
    var got = false
    if case .allowed = UrlRules.check(url, allowlist: list) { got = true }
    expect(got == native, "\(patternsKey) url \(url): expected \(native) (Dart \(dart)), Swift \(got)")
  }
}
for bad in ["**", "*.*", "*x", "*.", "* ", "*.com."] {
  expect(Allowlist.parse([bad]) == nil, "\(bad) is no pattern")
}
expect(Allowlist.parse(["*", "*"]) == nil, "* twice is refused")
for v in vectors["addresses"] as! [[String: Any]] {
  let text = v["address"] as! String
  let category = v["category"] as! String
  let got = AddressRules.classify(text: text).rawValue
  expect(got == category, "address \(text): Dart \(category), Swift \(got)")
}
expect(AddressRules.classify(text: "not an address") == .reserved, "text that is no address is never public")

// MARK: URL rules beyond the vectors

let urlList = Allowlist.parse(vectors["urlPatterns"] as! [String])!
func allowedURL(_ text: String) -> String? {
  if case .allowed(let t) = UrlRules.check(text, allowlist: urlList) { return t.url.absoluteString }
  return nil
}
expect(allowedURL("https://LibriVox.org.:443/a%20b?x=1#frag") == "https://librivox.org/a%20b?x=1", "checked URL form")
expect(allowedURL("https://librivox.org?x=1") == "https://librivox.org/?x=1", "empty path")
expect(allowedURL("https://librivox.org/b\u{00FC}cher") == "https://librivox.org/b%C3%BCcher", "non-ASCII path encoded")
expect(allowedURL("https://librivox.org:99999/a") == nil, "port out of range")
expect(allowedURL("https://librivox.org:443x/a") == nil, "port with letters")
expect(allowedURL("https://[2001:db8::1]/a") == nil, "IPv6 literal")
expect(allowedURL("https://librivox.org\\@evil.com/") == nil, "backslash")

// MARK: Headers

do {
  let ok = try HeaderRules.check(["Authorization": "Bearer t", "X-Key": "v"])
  expect(ok == ["authorization": "Bearer t", "x-key": "v"], "headers lower-cased")
} catch {
  expect(false, "valid headers refused")
}
for bad in [["Range": "bytes=0-"], ["Proxy-Authorization": "x"], ["X Bad": "v"], ["X": " v"], ["X": "a\u{7F}"]] {
  expect((try? HeaderRules.check(bad)) == nil, "header \(bad.keys.first!) refused")
}
expect((try? HeaderRules.check(["a": "1", "A": "2"])) == nil, "duplicate header refused")
expect(HeaderRules.validator("\"v1\"") == "\"v1\"" && HeaderRules.validator("a\u{0}") == nil, "validators")

// MARK: Ids and retry delays

expect(splitTransferId("entry-1/0")! == ("entry-1", 0), "id split")
for bad in ["../x/1", "entry-1/03", "entry-1/500", "a/b/1", "entry-1/", "/0", "e e/1"] {
  expect(splitTransferId(bad) == nil, "bad id \(bad)")
}
expect(transferRetryDelay(retry: 1) == 2 && transferRetryDelay(retry: 3) == 8, "backoff doubles")
expect(transferRetryDelay(retry: 6) == nil, "at most 5 retries")
expect(transferRetryDelay(retry: 1, retryAfter: 30) == 30, "Retry-After honoured")
expect(transferRetryDelay(retry: 1, retryAfter: 301) == nil, "Retry-After over the limit gives up")

// MARK: Part-file containment with two spellings of one directory

let fm = FileManager.default
let scratch = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
  "golpo-transfer-rules-\(UUID().uuidString)")
try fm.createDirectory(at: scratch.appendingPathComponent("real/Downloads"), withIntermediateDirectories: true)
// `link` -> `real`, as `/var` -> `/private/var` on a device.
try fm.createSymbolicLink(at: scratch.appendingPathComponent("link"), withDestinationURL: scratch.appendingPathComponent("real"))
let viaLink = scratch.appendingPathComponent("link/Downloads").path
let viaReal = scratch.appendingPathComponent("real/Downloads").path
let staging = StagingDirectory(root: viaLink)
for claimed in [viaLink + "/entry-1/0.part", viaReal + "/entry-1/0.part"] {
  let ok = (try? staging.checkClaimed(claimed, entryId: "entry-1", ordinal: 0)) != nil
  expect(ok, "either spelling of the part file is accepted")
}
expect(StagingDirectory(root: viaReal).root == staging.root, "one canonical root for both spellings")
for (claimed, entry, ordinal) in [
  (viaLink + "/entry-1/1.part", "entry-1", 0),
  (viaLink + "/entry-1/../../x/0.part", "entry-1", 0),
  (viaLink + "/./entry-1/0.part", "entry-1", 0),
  ("entry-1/0.part", "entry-1", 0),
  (scratch.path + "/elsewhere/entry-1/0.part", "entry-1", 0),
  (viaLink + "/../0.part", "..", 0),
  (viaLink + "/entry-1/600.part", "entry-1", 600),
] {
  expect((try? staging.checkClaimed(claimed, entryId: entry, ordinal: ordinal)) == nil, "refused: \(claimed.suffix(30))")
}
// A planted symlink inside the downloads directory leads nowhere.
try fm.createDirectory(at: scratch.appendingPathComponent("outside"), withIntermediateDirectories: true)
try fm.createSymbolicLink(
  at: scratch.appendingPathComponent("real/Downloads/evil"), withDestinationURL: scratch.appendingPathComponent("outside"))
expect((try? staging.partFile(entryId: "evil", ordinal: 0)) == nil, "a symlinked entry directory is refused")

// MARK: Spec parsing

let specArgs: [String: Any] = [
  "id": "entry-1/0", "entryId": "entry-1", "ordinal": 0, "url": "https://librivox.org/a.mp3",
  "partFile": viaReal + "/entry-1/0.part", "expectedBytes": 1000, "offset": 0,
  "headers": ["Authorization": "Bearer t"], "etag": "\"v1\"", "allowlist": ["librivox.org", "*.archive.org"],
  "title": "Dracula", "unmeteredOnly": true,
]
do {
  let spec = try TransferSpec.parse(specArgs, staging: staging)
  expect(spec.id == "entry-1/0" && spec.limit == 1000 && !spec.unknownSize && spec.unmeteredOnly, "spec parsed")
  expect(spec.headers == ["authorization": "Bearer t"], "spec headers")
} catch {
  expect(false, "a valid spec was refused: \(error)")
}
func refusal(_ change: [String: Any?]) -> String? {
  var args = specArgs
  for (k, v) in change {
    if let v = v { args[k] = v } else { args.removeValue(forKey: k) }
  }
  do {
    _ = try TransferSpec.parse(args, staging: staging)
    return nil
  } catch let e as InvalidTransferSpec {
    return e.message
  } catch {
    return "other"
  }
}
expect(refusal(["id": "entry-1/1"]) == "id does not match", "id mismatch")
expect(refusal(["url": "https://a b"]) == "url unreadable", "url unreadable")
expect(refusal(["partFile": viaReal + "/entry-2/0.part"]) == "part file is not the engine's own path", "other entry's part")
expect(refusal(["expectedBytes": -1]) == "expectedBytes out of range", "negative size")
expect(refusal(["expectedBytes": 4_294_967_297]) == "expectedBytes out of range", "size over the limit")
expect(refusal(["maxBytesWhenUnknown": 10]) == "maxBytesWhenUnknown out of range", "cap with a known size")
expect(refusal(["headers": ["Range": "bytes=0-"]]) == "forbidden header", "forbidden header")
expect(refusal(["allowlist": ["LibriVox.org"]]) == "allowlist not in normal form", "allowlist normal form")
expect(refusal(["allowlist": ["localhost.localhost"]]) == "allowlist not in normal form", "special-use allowlist")
expect(refusal(["etag": "a\u{1}"]) == "bad validator", "bad validator")
expect(refusal(["entryId": nil]) == "entryId missing", "missing entry id")

// MARK: Development hosts (add-reference-plugins task 4.20; DevHostChecks.swift)

checkDevHosts(specArgs: specArgs, staging: staging, scratch: scratch, expect: expect)

// MARK: Journal

let journalDir = scratch.appendingPathComponent("GolpoTransfer")
let journal = TransferJournal(directory: journalDir)
var record = JournalRecord(
  id: "entry-1/0", token: "t1", state: .running, baseLength: 400, expectedBytes: 1000, limit: 1000,
  unknownSize: false, resuming: true, fromResumeData: false, etag: "\"v1\"", originHost: "librivox.org",
  allowlist: ["librivox.org"], headerNames: ["authorization"])
journal.put(record)
expect(TransferJournal(directory: journalDir)["entry-1/0"]?.baseLength == 400, "journal round trip")
let saved = try String(contentsOf: journal.file, encoding: .utf8)
expect(!saved.contains(scratch.path) && !saved.contains("Bearer"), "the journal holds no path and no header value")
expect(
  (try? journalDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true,
  "the journal is excluded from backup")
journal.remove("entry-1/0")
expect(TransferJournal(directory: journalDir).records.isEmpty, "journal removal persisted")
expect(journal.segmentFile("entry-1/0").lastPathComponent == "entry-1-0.seg", "segment name")

checkJournalNeverStoresAUrl(scratch: scratch, expect: expect)
// DBR-207: no GolpoTransfer line shows a link's query (`app/` is five levels above the vectors file).
var appDir = URL(fileURLWithPath: arguments[1])
for _ in 0..<5 { appDir.deleteLastPathComponent() }
checkTransferLogNeverShowsAUrl(appDir: appDir, expect: expect)

// MARK: Hop audit

func audit(_ hops: [HopFact], vetted: [String] = []) -> HopVerdict {
  var r = record
  r.vettedHosts = vetted
  r.allowlist = ["librivox.org", "*.archive.org"]
  return HopAudit.judge(hops: hops, record: r)
}
let origin = "https://librivox.org/a.mp3"
let mirror = "https://ia800.archive.org/a.mp3"
expect(audit([]).checked == false, "no metrics: unchecked")
expect(audit([HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: ["Authorization"], status: 200)]).refusal == nil, "one public hop")
expect(audit([HopFact(url: origin, remoteAddress: "10.0.0.7", headerNames: [], status: 200)]).refusal == "connected to a private address", "rebinding to a private address is caught")
expect(audit([HopFact(url: origin, remoteAddress: "::ffff:127.0.0.1", headerNames: [], status: 200)]).refusal == "connected to a loopback address", "IPv4-mapped loopback is caught")
expect(audit([HopFact(url: origin, remoteAddress: nil, headerNames: [], status: 200)]).refusal == nil, "the vetted first hop needs no reported address")
expect(
  audit([
    HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 302),
    HopFact(url: "https://evil.example/x", remoteAddress: "93.184.216.35", headerNames: [], status: 200),
  ]).refusal == "a host not on the plugin's allowlist", "a redirect off the allowlist is caught")
expect(
  audit([
    HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: ["Authorization"], status: 302),
    HopFact(url: mirror, remoteAddress: "93.184.216.35", headerNames: ["authorization"], status: 200),
  ]).refusal == "descriptor headers were sent to another host", "headers to another host are caught")
expect(
  audit([
    HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: ["Authorization"], status: 302),
    HopFact(url: mirror, remoteAddress: "93.184.216.35", headerNames: [], status: 200),
  ]).refusal == nil, "a clean redirect to an allowlisted host")
expect(
  audit([
    HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 302),
    HopFact(url: mirror, remoteAddress: nil, headerNames: [], status: 200),
  ]).refusal == "a redirect the engine could not check", "an unvetted hop without an address is refused")
expect(
  audit(
    [
      HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 302),
      HopFact(url: mirror, remoteAddress: nil, headerNames: [], status: 200),
    ], vetted: ["ia800.archive.org"]
  ).refusal == nil, "a hop the delegate vetted needs no reported address")
expect(
  audit(
    Array(repeating: HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 302), count: 6)
      + [HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: [], status: 200)]
  ).refusal == "too many redirects", "at most 5 redirects")
expect(
  audit([HopFact(url: "http://librivox.org/a", remoteAddress: "93.184.216.34", headerNames: [], status: 200)]).refusal
    == "not an https link", "a cleartext hop is caught")

// `*`, any public website: other hosts pass, every other rule stays.
func anyAudit(_ url: String, address: String? = "93.184.216.35", headers: [String] = [], redirects: Int = 1) -> String? {
  var r = record
  r.allowlist = ["*"]
  let hops = Array(
    repeating: HopFact(url: origin, remoteAddress: "93.184.216.34", headerNames: ["Authorization"], status: 302),
    count: redirects)
  return HopAudit.judge(
    hops: hops + [HopFact(url: url, remoteAddress: address, headerNames: headers, status: 200)], record: r
  ).refusal
}
expect(anyAudit("https://x7.cdn.net/a") == nil, "* follows a redirect to a host nobody listed")
expect(anyAudit("https://x7.cdn.net/a", headers: ["authorization"]) == "descriptor headers were sent to another host", "* keeps the header rule")
expect(anyAudit("https://x7.cdn.net/a", address: nil) == "a redirect the engine could not check", "* keeps the vetting rule")
expect(anyAudit(origin, redirects: 6) == "too many redirects", "* keeps the redirect limit")
for address in ["10.0.0.1", "127.0.0.1", "169.254.169.254", "100.64.0.1", "224.0.0.1", "0.0.0.0", "::1", "::ffff:192.168.1.1", "64:ff9b::a00:1"] {
  expect(anyAudit("https://nas.example.net/a", address: address)?.hasPrefix("connected to a ") == true, "* keeps the address rule: \(address)")
}
for url in ["http://x7.cdn.net/a", "https://x7.cdn.net:8443/a", "https://user@x7.cdn.net/a", "https://8.8.8.8/a", "https://2130706433/a", "https://localhost/a", "https://printer/a", "https://nas.local/a", "https://mock-store.golpo.test/a"] {
  expect(anyAudit(url) != nil, "* refuses \(url)")
}

// MARK: Response rules

func outcome(_ change: (inout JournalRecord) -> Void, segment: Int64 = 600) -> String {
  var r = JournalRecord(
    id: "e/0", token: "t", state: .segment, baseLength: 400, expectedBytes: 1000, limit: 1000,
    unknownSize: false, resuming: true, fromResumeData: false, etag: "\"v1\"", originHost: "librivox.org",
    allowlist: ["librivox.org"], headerNames: [])
  r.status = 206
  r.contentRangeStart = 400
  r.responseEtag = "\"v1\""
  change(&r)
  switch ResponseRules.judge(r, segmentBytes: segment) {
  case .append: return "append"
  case .replace: return "replace"
  case .restart(let d): return "restart \(d)"
  case .retry(let k, let d, _): return "retry \(k) \(d)"
  case .fail(let k, let d): return "fail \(k) \(d)"
  }
}
expect(outcome { _ in } == "append", "206 at the offset appends")
expect(outcome { $0.contentRangeStart = 300 } == "restart range mismatch", "206 elsewhere restarts")
expect(outcome { $0.responseEtag = "\"v2\"" } == "restart validator changed", "changed ETag restarts")
expect(outcome { $0.status = 200 } == "replace", "200 to a range request replaces (restart counted by the engine)")
expect(outcome { $0.resuming = false; $0.baseLength = 0 } == "fail unknown partial answer to a full request", "206 to a full request")
expect(outcome { $0.status = 416 } == "restart range not satisfiable", "416 when resuming")
expect(outcome { $0.status = 403 } == "fail linkRejected HTTP 403", "403 is a rejected link")
expect(outcome { $0.status = 410 } == "fail linkRejected HTTP 410", "410 is a rejected link")
expect(outcome { $0.status = 404 } == "fail notFound HTTP 404", "404")
expect(outcome { $0.status = 503 } == "retry server HTTP 503", "503 retried")
expect(outcome { $0.status = 500 } == "retry server HTTP 500", "500 retried")
expect(outcome { $0.status = 302 } == "fail unknown redirect not followed (HTTP 302)", "an unfollowed redirect")
expect(outcome { $0.status = nil } == "fail unknown no HTTP answer", "no answer")
expect(outcome { $0.fromResumeData = true; $0.contentRangeStart = 700 } == "append", "resume data continues its own range")
expect(
  outcome({ $0.fromResumeData = true; $0.status = 200 }, segment: 1000) == "replace",
  "resume data answered with the full body replaces")
expect(ResponseRules.contentRangeStart("bytes 400-999/1000") == 400, "Content-Range")
expect(ResponseRules.contentRangeStart("bytes 400-999/*") == 400, "Content-Range unknown length")
for bad in ["bytes400-999/1000", "bytes 400-/1000", "items 1-2/3", "bytes 9-1/10", nil] {
  expect(ResponseRules.contentRangeStart(bad) == nil, "bad Content-Range \(bad ?? "nil")")
}
expect(ResponseRules.retryAfterSeconds("120") == 120 && ResponseRules.retryAfterSeconds("-1") == nil, "Retry-After")
func kind(_ code: Int, _ info: [String: Any] = [:]) -> String {
  let (k, d, t) = ResponseRules.classify(NSError(domain: NSURLErrorDomain, code: code, userInfo: info))
  return "\(k)\(t ? " retry" : ""): \(d)"
}
expect(kind(NSURLErrorServerCertificateUntrusted).hasPrefix("unsafeLink:"), "an untrusted certificate is a policy refusal")
expect(kind(NSURLErrorAppTransportSecurityRequiresSecureConnection).hasPrefix("unsafeLink:"), "ATS refusal")
expect(kind(NSURLErrorNotConnectedToInternet).hasPrefix("network retry:"), "offline is retried")
expect(kind(NSURLErrorTimedOut) == "network retry: connection stalled", "timeout")
expect(kind(NSURLErrorHTTPTooManyRedirects) == "unknown: too many redirects", "redirect loop")
expect(kind(-424242) == "unknown: transfer error (URL error -424242)", "anything else names its code")
let full = NSError(
  domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile,
  userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
expect(ResponseRules.classify(full).0 == "storageFull", "a full disk is storageFull")
expect(ResponseRules.fileFailure(NSError(domain: NSCocoaErrorDomain, code: 513), "part file error") == ("unknown", "part file error (NSCocoaErrorDomain 513)"), "file errors name their code")

// MARK: Pre-resolution

expect(PreResolver.judge(.success([[127, 0, 0, 1]])) == .refused("the host resolved to a loopback address"), "loopback refused")
expect(
  PreResolver.judge(.success([[93, 184, 216, 34], [192, 168, 1, 1]])) == .refused("the host resolved to a private address"),
  "any private address refuses the hop")
expect(PreResolver.judge(.success([])) == .lookupFailed("name lookup returned no address"), "empty lookup is a network error")
expect(PreResolver.judge(.success([[93, 184, 216, 34]])) == .allowed(addresses: 1), "public address allowed")
let done = DispatchSemaphore(value: 0)
var localhost: HopVetting?
PreResolver.vet(host: "localhost", queue: DispatchQueue.global()) {
  localhost = $0
  done.signal()
}
_ = done.wait(timeout: .now() + 15)
if case .refused = localhost { expect(true, "") } else {
  expect(false, "localhost through getaddrinfo: \(String(describing: localhost))")
}

// MARK: Log cleaning

let cleaned = TransferLog.clean("failed for https://h.example/a/b?token=abc Bearer xyz")
expect(!cleaned.contains("abc") && !cleaned.contains("xyz") && !cleaned.contains("/a/b"), "log text cleaned: \(cleaned)")

try? fm.removeItem(at: scratch)

if failures.isEmpty {
  print("transfer rules: PASS (\(checks) checks, \(devHostsCompile))")
  exit(0)
}
for f in failures { print("FAIL \(f)") }
print("transfer rules: FAIL (\(failures.count) of \(checks) checks, \(devHostsCompile))")
exit(1)
