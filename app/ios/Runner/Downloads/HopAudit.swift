import Foundation

// The after-the-fact check of every hop of a finished task, from its
// connection metrics (add-search-and-downloads task 3.17; design D12).
//
// Why: a background session does not let the engine pin a connection, and
// the system follows redirects itself when it handles the task without the
// app (Apple: "tasks in background sessions automatically follow
// redirects"; the redirect delegate runs only while the app runs). The
// engine vets what it is shown BEFORE a connection (the first hop at start,
// each redirect it is asked about); the metrics, delivered before the task
// completes, then show every request actually made, with the address the
// system connected to. A body whose hops break a rule is thrown away and
// the transfer fails as `unsafeLink` (or `unknown` for too many
// redirects). What this cannot undo is the request itself: see the
// residual risks in `PreResolution.swift`.
//
// Foundation only: [judge(hops:record:)] is checked on the Mac by
// `make test-ios-rules`.

/// One request of a task, as the metrics report it.
struct HopFact {
  let url: String?
  /// The address the system connected to (nil: not reported, e.g. reused
  /// connection or a proxy).
  let remoteAddress: String?
  /// Names of the request's header fields.
  let headerNames: [String]
  /// The response status (nil: no response).
  let status: Int?
}

struct HopVerdict: Equatable {
  /// The metrics were seen (true) or there were none to judge (false).
  let checked: Bool
  let refusal: String?
  let kind: String?
  let summary: String
}

enum HopAudit {
  static func judge(_ metrics: URLSessionTaskMetrics, record: JournalRecord) -> HopVerdict {
    let hops = metrics.transactionMetrics.map { t in
      HopFact(
        url: t.request.url?.absoluteString,
        remoteAddress: t.remoteAddress,
        headerNames: Array((t.request.allHTTPHeaderFields ?? [:]).keys),
        status: (t.response as? HTTPURLResponse)?.statusCode)
    }
    return judge(hops: hops, record: record)
  }

  /// The rules, on plain facts:
  /// * every request URL passes [UrlRules.check] with the transfer's
  ///   allowlist (https, default port, no credentials, no IP literal, on
  ///   the allowlist);
  /// * at most [TransferLimits.maxTransferRedirects] redirect answers;
  /// * every connected address that is reported is public (or, in a DEBUG
  ///   compile with development hosts, exactly the configured address of a
  ///   listed name);
  /// * a host that was not vetted before its connection (the first hop's
  ///   host, or a redirect this engine vetted) must have a reported, public
  ///   address;
  /// * no request to another host than the descriptor's carries a
  ///   descriptor header.
  ///
  /// The record's `addressExemption` (DEBUG compiles started with
  /// development hosts only) lets a listed name's hop connect to exactly
  /// the configured address, when the allowlist names that host (`*` does
  /// not reach it); nothing else changes.
  static func judge(hops: [HopFact], record: JournalRecord) -> HopVerdict {
    if hops.isEmpty {
      return HopVerdict(checked: false, refusal: nil, kind: nil, summary: "none reported")
    }
    guard let allowlist = Allowlist.parse(record.allowlist) else {
      return HopVerdict(checked: true, refusal: "the allowlist is not valid", kind: "unknown", summary: "allowlist unreadable")
    }
    let descriptorHeaders = Set(record.headerNames)
    var redirects = 0
    var hosts: [String] = []
    for (i, hop) in hops.enumerated() {
      guard let url = hop.url else { continue }
      let host: String
      switch UrlRules.check(url, allowlist: allowlist) {
      case .refused(let reason):
        return HopVerdict(checked: true, refusal: reason, kind: "unsafeLink", summary: "hop \(i) refused: \(reason)")
      case .allowed(let t):
        host = t.host
      }
      hosts.append(host)
      let exemption = allowlist.exemption(record.addressExemption, for: host)
      if let status = hop.status, (300...399).contains(status), status != 304 { redirects += 1 }
      let vettedBefore = host == record.originHost || record.vettedHosts.contains(host)
      if let address = hop.remoteAddress {
        let category = AddressRules.classify(text: address)
        // Development hosts (DEBUG compiles only, task 4.20 of
        // add-reference-plugins): exactly the configured address of a
        // listed name passes; nil in every other compile and start.
        let exempt = !category.isPublic && (exemption?.exempts(host: host, addressText: address) ?? false)
        if !category.isPublic && !exempt {
          var refusal = "connected to a \(category.rawValue) address"
          if let dev = exemption, dev.lists(host) { refusal = dev.refusal(category) }
          return HopVerdict(
            checked: true, refusal: refusal, kind: "unsafeLink",
            summary: "hop \(i) to \(host) connected to a \(category.rawValue) address")
        }
      } else if !vettedBefore {
        return HopVerdict(
          checked: true, refusal: "a redirect the engine could not check", kind: "unsafeLink",
          summary: "hop \(i) to \(host): not vetted and no address reported")
      }
      if host != record.originHost
        && hop.headerNames.contains(where: { descriptorHeaders.contains($0.lowercased()) })
      {
        return HopVerdict(
          checked: true, refusal: "descriptor headers were sent to another host", kind: "unsafeLink",
          summary: "hop \(i) to \(host) carried descriptor headers")
      }
    }
    if redirects > TransferLimits.maxTransferRedirects {
      return HopVerdict(checked: true, refusal: "too many redirects", kind: "unknown", summary: "\(redirects) redirects")
    }
    return HopVerdict(
      checked: true, refusal: nil, kind: nil,
      summary: "\(hops.count) request(s), \(redirects) redirect(s), hosts \(hosts.joined(separator: ","))")
  }
}
