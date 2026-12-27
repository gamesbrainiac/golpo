import Foundation

// add-reference-plugins task 4.20 (design D9 point 2): the iOS transfer
// engine's development hosts. `run.sh` compiles these rules twice:
//
// - with `-D DEBUG` (as the Runner target's Debug configuration does): the
//   case table, the same as Android's `DevHostExemptionTest.kt`;
// - without it (as Release and Profile do): the same `start` map gives no
//   exemption and loopback stays refused; `run.sh` then checks that binary
//   holds no development-host marker at all.
//
// What a simulator does (the system's name lookup through the Mac's
// `/etc/hosts`, the metrics' reported address, TLS against the simulator
// keychain's CA) is the iOS journey's (task 6.7).

/// The compile these checks ran in.
#if DEBUG
  let devHostsCompile = "DEBUG compile"
#else
  let devHostsCompile = "release compile"
#endif

/// Runs the checks; [expect] is the harness's. [specArgs] is a valid
/// `start` map for [staging].
func checkDevHosts(
  specArgs: [String: Any], staging: StagingDirectory, scratch: URL,
  expect: (Bool, @autoclosure () -> String) -> Void
) {
  let store = "mock-store.golpo.test"
  let configured = "127.0.0.1"
  var devArgs = specArgs
  devArgs["url"] = "https://\(store)/files/c1.mp3"
  devArgs["allowlist"] = [store, "cdn.golpo.test"]
  devArgs["devHostNames"] = [store]
  devArgs["devHostAddress"] = configured

  guard let spec = try? TransferSpec.parse(devArgs, staging: staging) else {
    expect(false, "a start map with development hosts parses")
    return
  }

  #if DEBUG
    // MARK: Parsing

    let dev = spec.addressExemption
    expect(dev != nil, "the configured names and address give an exemption")
    expect(spec.devHosts == DevHostExemption(names: [store], address: [127, 0, 0, 1]), "parsed as sent")
    var lan = devArgs
    lan["devHostAddress"] = "192.168.1.20"
    expect(DevHostExemptions.parse(lan) != nil, "a private configured address is accepted")
    let bad: [(Any?, Any?)] = [
      ([store], "8.8.8.8"),  // public
      ([store], "0.0.0.0"),  // unspecified
      ([store], "169.254.1.1"),  // link-local
      ([store], "100.64.0.1"),  // shared address space
      ([store], "10.0.2.256"),
      ([store], "010.0.2.2"),
      ([store], "10.0.2"),
      ([store], " 127.0.0.1"),
      ([store], "::1"),  // IPv6 is not accepted
      ([store], "::ffff:127.0.0.1"),
      ([store], "localhost"),  // never a lookup
      ([store], 10),
      ([store], nil),
      ([String](), configured),
      (["Mock-Store.golpo.test"], configured),  // not in normal form
      (["mock-store.golpo.test."], configured),
      (["*.golpo.test"], configured),
      ([store, 7] as [Any], configured),
      (store, configured),
      (nil, configured),
      ((0...DevHostExemptions.maxNames).map { "h\($0).golpo.test" }, configured),
    ]
    for (names, address) in bad {
      var args = devArgs
      args["devHostNames"] = names
      args["devHostAddress"] = address
      expect(DevHostExemptions.parse(args) == nil, "no exemption: \(String(describing: names)) at \(String(describing: address))")
      let parsed = try? TransferSpec.parse(args, staging: staging)
      expect(parsed != nil && parsed?.devHosts == nil, "malformed values never refuse the transfer")
    }
    expect((try? TransferSpec.parse(specArgs, staging: staging))?.devHosts == nil, "without the keys there is no exemption")

    // MARK: Pre-resolution

    func vet(_ host: String, _ addresses: [[UInt8]]) -> HopVetting {
      PreResolver.judge(.success(addresses), host: host, exemption: dev)
    }
    let loopback: [UInt8] = [127, 0, 0, 1]
    expect(vet(store, [loopback]) == .allowed(addresses: 1), "a listed name at the configured address is allowed")
    if case .refused(let r) = vet(store, [[10, 0, 0, 7]]) {
      expect(r.hasPrefix(devHostsMarker), "a listed name at another private address: the development refusal")
    } else {
      expect(false, "a listed name at another private address is refused")
    }
    expect(
      vet("cdn.golpo.test", [loopback]) == .refused("the host resolved to a loopback address"),
      "an unlisted name at the configured address is refused")
    if case .refused = vet(store, [loopback, [192, 168, 1, 1]]) {
      expect(true, "")
    } else {
      expect(false, "the configured address mixed with another private one is refused")
    }
    if case .refused = vet(store, [[192, 168, 1, 1], loopback]) {
      expect(true, "")
    } else {
      expect(false, "mixed answers are refused in either order")
    }
    if case .refused = vet(store, [[127, 0, 0, 2]]) {
      expect(true, "")
    } else {
      expect(false, "another loopback address is refused")
    }
    if case .refused = vet(store, [[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]]) {
      expect(true, "")
    } else {
      expect(false, "the IPv6 loopback of a listed name is refused")
    }
    expect(vet(store, [loopback, [93, 184, 216, 34]]) == .allowed(addresses: 2), "a public address still passes")
    expect(
      PreResolver.judge(.success([loopback]), host: store) == .refused("the host resolved to a loopback address"),
      "without an exemption the configured address is refused")

    // MARK: Hop audit (per hop, from the connection metrics)

    var record = JournalRecord(
      id: "entry-1/0", token: "t1", state: .running, baseLength: 0, expectedBytes: 1000, limit: 1000,
      unknownSize: false, resuming: false, fromResumeData: false, etag: nil, originHost: store,
      allowlist: [store, "cdn.golpo.test", "other.golpo.test"], headerNames: []
    ).keepingDevHosts(of: spec)
    var storeTwo = devArgs
    storeTwo["devHostNames"] = [store, "other.golpo.test"]
    let twoNames = try? TransferSpec.parse(storeTwo, staging: staging)
    func audit(_ hops: [HopFact], _ r: JournalRecord = record) -> String? {
      HopAudit.judge(hops: hops, record: r).refusal
    }
    let origin = "https://\(store)/files/c1.mp3"
    expect(audit([HopFact(url: origin, remoteAddress: configured, headerNames: [], status: 200)]) == nil, "audit: the configured address")
    expect(
      audit([HopFact(url: origin, remoteAddress: "10.0.0.7", headerNames: [], status: 200)])?.hasPrefix(devHostsMarker) == true,
      "audit: a listed name at another private address")
    expect(
      audit([HopFact(url: origin, remoteAddress: "::ffff:127.0.0.1", headerNames: [], status: 200)]) != nil,
      "audit: the IPv4-mapped spelling is not the configured address")
    expect(
      audit([
        HopFact(url: origin, remoteAddress: configured, headerNames: [], status: 302),
        HopFact(url: "https://cdn.golpo.test/c1.mp3", remoteAddress: configured, headerNames: [], status: 200),
      ]) == "connected to a loopback address", "audit: a redirect to an unlisted name at the configured address")
    if let two = twoNames {
      let r2 = record.keepingDevHosts(of: two)
      expect(
        audit(
          [
            HopFact(url: origin, remoteAddress: configured, headerNames: [], status: 302),
            HopFact(url: "https://other.golpo.test/c1.mp3", remoteAddress: configured, headerNames: [], status: 200),
          ], r2) == nil, "audit: a redirect between listed names at the configured address")
      expect(
        audit(
          [
            HopFact(url: origin, remoteAddress: configured, headerNames: [], status: 302),
            HopFact(url: "https://other.golpo.test/c1.mp3", remoteAddress: "10.0.0.7", headerNames: [], status: 200),
          ], r2)?.hasPrefix(devHostsMarker) == true, "audit: each hop is checked again")
    } else {
      expect(false, "two listed names parse")
    }
    expect(
      audit([HopFact(url: "https://\(store):8443/files/c1.mp3", remoteAddress: configured, headerNames: [], status: 200)])
        == "a link to a non-default port", "audit: the default port rule is unchanged")
    expect(
      audit([HopFact(url: "https://evil.example/x", remoteAddress: configured, headerNames: [], status: 200)])
        == "a host not on the plugin's allowlist", "audit: the allowlist still applies")
    record.devHosts = nil
    expect(
      audit([HopFact(url: origin, remoteAddress: configured, headerNames: [], status: 200)]) == "connected to a loopback address",
      "audit: a record without development hosts refuses the configured address")

    // MARK: `*` (any public website) never reaches a development host

    let any = Allowlist.parse(["*"])!
    expect(any.exemption(dev, for: store) == nil, "* gives no exemption")
    expect(Allowlist.parse(["*", store])!.exemption(dev, for: store) != nil, "* beside the name keeps it")
    var anyRecord = record.keepingDevHosts(of: spec)
    anyRecord.allowlist = ["*"]
    expect(
      audit([HopFact(url: origin, remoteAddress: configured, headerNames: [], status: 200)], anyRecord) != nil,
      "audit: * does not cover the development name")
    var realArgs = devArgs
    realArgs["devHostNames"] = ["librivox.org"]
    if let real = try? TransferSpec.parse(realArgs, staging: staging) {
      let hop = [HopFact(url: "https://librivox.org/a", remoteAddress: configured, headerNames: [], status: 200)]
      expect(
        audit(hop, anyRecord.keepingDevHosts(of: real)) == "connected to a loopback address",
        "audit: a development name only * covers is refused")
      anyRecord.allowlist = ["*", "librivox.org"]
      expect(audit(hop, anyRecord.keepingDevHosts(of: real)) == nil, "audit: named beside * it passes")
    } else {
      expect(false, "a public development name parses")
    }

    // MARK: URL rules are untouched

    if case .refused(let r) = UrlRules.check("https://\(store):8443/files/c1.mp3", allowlist: spec.allowlist) {
      expect(r == "a link to a non-default port", "a listed name on port 8443 is refused before any lookup")
    } else {
      expect(false, "a listed name on port 8443 is refused")
    }
    if case .refused = UrlRules.check("http://\(store)/files/c1.mp3", allowlist: spec.allowlist) {
      expect(true, "")
    } else {
      expect(false, "a listed name over cleartext is refused")
    }

    // MARK: Journal round trip

    let dir = scratch.appendingPathComponent("DevHostJournal")
    let journal = TransferJournal(directory: dir)
    journal.put(record.keepingDevHosts(of: spec))
    expect(
      TransferJournal(directory: dir)["entry-1/0"]?.devHosts == spec.devHosts,
      "the exemption survives the journal's round trip")
    try? FileManager.default.removeItem(at: dir)
  #else
    // A release or profile compile: the same start map gives nothing.
    expect(spec.addressExemption == nil, "release compile: no exemption from the start map")
    let record = JournalRecord(
      id: "entry-1/0", token: "t1", state: .running, baseLength: 0, expectedBytes: 1000, limit: 1000,
      unknownSize: false, resuming: false, fromResumeData: false, etag: nil, originHost: store,
      allowlist: [store], headerNames: []
    ).keepingDevHosts(of: spec)
    expect(record.addressExemption == nil, "release compile: the journal record has no exemption")
    expect(
      PreResolver.judge(.success([[127, 0, 0, 1]]), host: store, exemption: spec.addressExemption)
        == .refused("the host resolved to a loopback address"),
      "release compile: the configured address of a listed name is refused")
    expect(
      HopAudit.judge(
        hops: [HopFact(url: "https://\(store)/files/c1.mp3", remoteAddress: configured, headerNames: [], status: 200)],
        record: record
      ).refusal == "connected to a loopback address", "release compile: the audit refuses it too")
    _ = scratch
  #endif
}
