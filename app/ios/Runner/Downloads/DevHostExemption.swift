#if DEBUG
  import Foundation

  // DEBUG COMPILES ONLY: the development hosts of the iOS transfer engine
  // (add-reference-plugins design D9 point 2; task 4.20), the twin of the
  // Android debug source set's `DevHostExemptions.kt`. Everything between
  // `#if DEBUG` and `#else` is absent from release and profile compiles
  // (only the Runner target's Debug configuration sets the DEBUG condition;
  // `ios_dev_hosts_test.dart` checks that, and `make test-ios-rules`
  // compiles the rules without it and checks the binary holds no
  // [devHostsMarker]).
  //
  // Dart sends `devHostNames` (the fixed list of `golpo_plugin_host`) and
  // `devHostAddress` (the configured address; `127.0.0.1` on the simulator,
  // which shares the Mac's network) in a `start` map only when the app was
  // built with `GOLPO_DEV_HOSTS` (`app/lib/platform/downloads/
  // dev_hosts_channel.dart`). A missing, malformed or out-of-range value
  // means no exemption (fail closed), never a refused transfer.
  //
  // What it allows is narrow: a resolved address that is not public passes
  // only for a listed name AND only if it is exactly the configured IPv4
  // address, both at pre-resolution and in the connection metrics' audit of
  // every hop. A listed name at any other non-public address, an unlisted
  // name at the configured address, and an answer mixing the configured
  // address with another non-public one are refused as before; HTTPS, port
  // 443, the allowlist and the per-hop checks are unchanged.

  /// A string present only in compiles that contain this code (DEBUG); the
  /// same value as `devHostsMarker` in `golpo_plugin_host`.
  let devHostsMarker = "golpo-dev-hosts-enabled-d9-4f2c81"

  enum DevHostExemptions {
    static let namesKey = "devHostNames"
    static let addressKey = "devHostAddress"

    /// More names than the fixed list could ever hold: not ours.
    static let maxNames = 16

    /// The exemption [args] carry, or nil: nil when either key is missing,
    /// a name is not a host name in normal form, or the address is not an
    /// IPv4 loopback or private dotted-quad literal (IPv6 is not accepted).
    static func parse(_ args: [String: Any]) -> DevHostExemption? {
      guard let rawNames = args[namesKey] as? [Any], let rawAddress = args[addressKey] as? String else {
        return nil
      }
      if rawNames.isEmpty || rawNames.count > maxNames { return nil }
      var names: [String] = []
      for n in rawNames {
        guard let name = n as? String, HostRules.normalizeHostName(name) == name else { return nil }
        if !names.contains(name) { names.append(name) }
      }
      guard let address = dottedQuad(rawAddress) else { return nil }
      let category = AddressRules.classify(address)
      if category != .loopback && category != .private { return nil }
      return DevHostExemption(names: names.sorted(), address: address)
    }

    /// A dotted-quad literal (no leading zeros, each part 0...255) to its
    /// four bytes, without any name lookup.
    static func dottedQuad(_ text: String) -> [UInt8]? {
      let parts = text.split(separator: ".", omittingEmptySubsequences: false)
      guard parts.count == 4 else { return nil }
      var out: [UInt8] = []
      for p in parts {
        guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        if p.count > 1 && p.first == "0" { return nil }
        guard let v = Int(p), v <= 255 else { return nil }
        out.append(UInt8(v))
      }
      return out
    }
  }

  /// See [DevHostExemptions]. Stored with the transfer (journal), so the
  /// audit of a task finished while the app was not running applies the
  /// same exemption.
  struct DevHostExemption: AddressExemption, Codable, Equatable {
    /// Sorted.
    let names: [String]
    /// Four bytes.
    let address: [UInt8]

    func exempts(host: String, address: [UInt8]) -> Bool {
      lists(host) && self.address.count == 4 && address == self.address
    }

    func lists(_ host: String) -> Bool { names.contains(host) }

    func refusal(_ category: AddressCategory) -> String {
      "\(devHostsMarker): a development name resolved to a \(category.rawValue) address "
        + "that is not the configured development address"
    }
  }

  extension TransferSpec {
    var addressExemption: AddressExemption? { devHosts }
  }

  extension JournalRecord {
    var addressExemption: AddressExemption? { devHosts }

    /// This record with [spec]'s development hosts.
    func keepingDevHosts(of spec: TransferSpec) -> JournalRecord {
      var r = self
      r.devHosts = spec.devHosts
      return r
    }
  }
#else
  // RELEASE AND PROFILE COMPILES: no development hosts. Nothing makes an
  // AddressExemption, whatever a `start` map carries.
  extension TransferSpec {
    var addressExemption: AddressExemption? { nil }
  }

  extension JournalRecord {
    var addressExemption: AddressExemption? { nil }

    /// This record unchanged: there are no development hosts to keep.
    func keepingDevHosts(of spec: TransferSpec) -> JournalRecord { self }
  }
#endif
