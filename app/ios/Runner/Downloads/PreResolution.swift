import Foundation

// Pre-resolution (add-search-and-downloads task 3.17; design D12): the iOS
// background session resolves names inside the system's transfer daemon
// (nsurlsessiond), so the engine cannot pin a connection to a vetted
// address as the Dart and Android engines do. Instead, before a task is
// made for a host, and again for every redirect hop the engine is asked
// about, it resolves the host itself and refuses the hop when ANY address
// is not public (the same rule as `SecureTransferPolicy.check`).
//
// RESIDUAL RISK (accepted in the design's Risks): the daemon resolves the
// name again on its own. A hostile DNS server can answer this lookup with
// a public address and the daemon's with a private one (DNS rebinding),
// and the request then reaches that private address. The engine detects
// it afterwards from the task's connection metrics (the remote address of
// every transaction) and throws the body away with "unsafeLink", but the
// request itself was made. Android pins the socket and has no such window.
//
// Foundation only: compiled for macOS by `make test-ios-rules` too.

/// The answer of one hop's pre-resolution.
enum HopVetting: Equatable {
  /// Every address was public.
  case allowed(addresses: Int)
  /// An address was not public: nothing may connect.
  case refused(String)
  /// The lookup failed or timed out: a network error, retried.
  case lookupFailed(String)
}

enum PreResolver {
  /// Resolves [host] with `getaddrinfo` on a background thread and vets
  /// every address; [done] runs on [queue]. A lookup that takes longer
  /// than the DNS timeout is a failure (the thread is left to finish).
  ///
  /// [exemption] is nil except in a DEBUG compile started with development
  /// hosts (add-reference-plugins task 4.20; `AddressExemption.swift`).
  static func vet(
    host: String, exemption: AddressExemption? = nil, queue: DispatchQueue,
    lookup: @escaping (String) -> Result<[[UInt8]], LookupError> = systemLookup,
    done: @escaping (HopVetting) -> Void
  ) {
    let lock = NSLock()
    var answered = false
    func answer(_ v: HopVetting) {
      lock.lock()
      let first = !answered
      answered = true
      lock.unlock()
      if first { queue.async { done(v) } }
    }
    DispatchQueue.global(qos: .utility).async {
      answer(judge(lookup(host), host: host, exemption: exemption))
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + TransferLimits.dnsTimeoutSeconds) {
      answer(.lookupFailed("name lookup timed out"))
    }
  }

  /// The vetting of a lookup's result for [host]. With an [exemption]
  /// (DEBUG compiles only), an address that is not public passes only when
  /// it exempts exactly that address for that listed name; any other
  /// non-public address in the same answer still refuses the hop.
  static func judge(
    _ result: Result<[[UInt8]], LookupError>, host: String = "", exemption: AddressExemption? = nil
  ) -> HopVetting {
    switch result {
    case .failure(let e):
      return .lookupFailed(e.detail)
    case .success(let addresses):
      if addresses.isEmpty { return .lookupFailed("name lookup returned no address") }
      for a in addresses {
        let category = AddressRules.classify(a)
        if category.isPublic { continue }
        let refusal = "the host resolved to a \(category.rawValue) address"
        guard let dev = exemption else { return .refused(refusal) }
        if let reason = dev.judge(host: host, address: a, category: category, refusal: refusal) {
          return .refused(reason)
        }
      }
      return .allowed(addresses: min(addresses.count, TransferLimits.maxResolvedAddresses))
    }
  }

  struct LookupError: Error {
    let detail: String
  }

  /// Every IPv4 and IPv6 address `getaddrinfo` gives for [host].
  static func systemLookup(_ host: String) -> Result<[[UInt8]], LookupError> {
    var hints = addrinfo()
    hints.ai_family = AF_UNSPEC
    hints.ai_socktype = SOCK_STREAM
    var list: UnsafeMutablePointer<addrinfo>?
    let status = getaddrinfo(host, "443", &hints, &list)
    if status != 0 {
      return .failure(LookupError(detail: "name lookup failed (EAI \(status))"))
    }
    defer { freeaddrinfo(list) }
    var out: [[UInt8]] = []
    var cursor = list
    while let info = cursor {
      if let sa = info.pointee.ai_addr {
        switch Int32(info.pointee.ai_family) {
        case AF_INET:
          sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { p in
            var a = p.pointee.sin_addr
            out.append(withUnsafeBytes(of: &a) { Array($0) })
          }
        case AF_INET6:
          sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { p in
            var a = p.pointee.sin6_addr
            out.append(withUnsafeBytes(of: &a) { Array($0) })
          }
        default:
          break
        }
      }
      cursor = info.pointee.ai_next
    }
    return .success(out)
  }
}
