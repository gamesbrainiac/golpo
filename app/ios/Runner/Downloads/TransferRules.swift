import Foundation

// The security rules of the iOS background transfer engine
// (add-search-and-downloads task 3.17; design D12): host name normalisation,
// allowlist matching, address classification, URL and header rules. A
// line-by-line port of the Kotlin engine's `HostRules.kt`, `AddressRules.kt`
// and `TransferSpec.kt` rules (SRD-316), which are themselves ports of
// golpo_core's `host_name.dart`, `punycode.dart`, `domain_allowlist.dart`,
// `address_policy.dart` and `SecureTransferPolicy.urlRefusal`. All three
// sides are checked against the same vectors
// (`app/test/platform/downloads/fixtures/transfer_security_vectors.json`):
// `make test-ios-rules` compiles this file with the host Swift compiler and
// runs them (no simulator).
//
// Foundation only: this file is also compiled for macOS by that check.

/// Limits of the native engine: the values of golpo_core's `DownloadLimits`
/// and `ContractLimits` (the same numbers as `NativeTransferLimits.kt`).
enum TransferLimits {
  static let maxFiles = 500
  static let maxFileBytes: Int64 = 4_294_967_296
  static let maxUnknownSizeBytes: Int64 = 104_857_600
  static let maxEntryIdLength = 64
  static let maxTransferRetries = 5
  static let retryBaseSeconds: TimeInterval = 2
  static let retryMaxDelaySeconds: TimeInterval = 60
  static let maxRetryAfterSeconds: TimeInterval = 300
  static let maxTransferRestarts = 3
  static let maxTransferRedirects = 5
  static let dnsTimeoutSeconds: TimeInterval = 10
  static let maxResolvedAddresses = 16
  static let httpsPort = 443
  static let requestTimeoutSeconds: TimeInterval = 60
  /// How long the system may keep one background task alive (also waiting
  /// for an allowed network).
  static let resourceTimeoutSeconds: TimeInterval = 3 * 24 * 60 * 60
  static let progressBytes: Int64 = 4 * 1024 * 1024
  static let progressIntervalSeconds: TimeInterval = 0.5
  /// How long `pause`, `cancel` and `acknowledge` wait for a task to stop.
  static let stopWaitSeconds: TimeInterval = 10
  /// How long a finished file keeps the app awake for Dart to verify it.
  static let finaliseSeconds: TimeInterval = 25
  /// Resume data kept in memory (never on disk: it holds the request).
  static let maxResumeEntries = 8

  // Contract limits (`ContractLimits`) re-checked on what Dart sends.
  static let urlMaxLength = 2048
  static let maxHeaders = 16
  static let headerNameMaxLength = 64
  static let headerValueMaxLength = 4096
  static let validatorMaxLength = 1024
  static let titleMaxLength = 200
  static let maxAllowlistPatterns = 64
}

/// Thrown for anything Dart sent that the engine will not accept. The
/// message is fixed text naming the check, never a value.
struct InvalidTransferSpec: Error {
  let message: String
  init(_ message: String) { self.message = message }
}

// MARK: - Host names

/// `normalizeHostName` of host_name.dart, and the IDNA rules it uses.
enum HostRules {
  static let maxLabelLength = 63
  static let maxNameLength = 253

  /// Same set as `specialUseNames` in domain_allowlist.dart.
  static let specialUseNames: Set<String> = [
    "alt", "arpa", "corp", "home", "internal", "intranet", "invalid", "lan",
    "local", "localdomain", "localhost", "onion",
  ]

  /// `[\s/\\:@?#%\[\]*]` (Java's `\s`: ASCII whitespace only).
  private static let structural: Set<UInt32> = Set(
    [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D] + Array("/\\:@?#%[]*".unicodeScalars.map { $0.value }))

  /// `_mappedRanges` of host_name.dart.
  private static let mappedRanges: [ClosedRange<UInt32>] = [
    0x00AA...0x00AA, 0x00BA...0x00BA, 0x00DF...0x00DF, 0x02B0...0x02FF,
    0x03C2...0x03C2, 0x1D2C...0x1DBF, 0x200C...0x200D, 0x2070...0x209F,
    0x2100...0x214F, 0x2150...0x218F, 0x2460...0x24FF, 0x2C7C...0x2C7D,
    0x2D6F...0x2D6F, 0x2F00...0x2FDF, 0x3131...0x318F, 0x3200...0x33FF,
    0xA69C...0xA69D, 0xA770...0xA770, 0xA7F2...0xA7F4, 0xA7F8...0xA7F9,
    0xAB5C...0xAB5F, 0xF900...0xFAFF, 0xFB00...0xFDFF, 0xFE00...0xFE0F,
    0xFE30...0xFE4F, 0xFE50...0xFE6F, 0xFE70...0xFEFF, 0xFF00...0xFFEF,
    0x1D400...0x1D7FF, 0x1E030...0x1E08F, 0x1EE00...0x1EEFF, 0x1F100...0x1F1FF,
    0x2F800...0x2FA1F, 0xE0000...0xE0FFF,
  ]

  private static func isMapped(_ c: UInt32) -> Bool { mappedRanges.contains { $0.contains(c) } }

  private static func isLdh(_ c: UInt32) -> Bool {
    (0x61...0x7A).contains(c) || (0x30...0x39).contains(c) || c == 0x2D
  }

  /// `\p{Ll}\p{Lo}\p{Lm}\p{Mn}\p{Mc}\p{Nd}`.
  private static func isAllowedUnicode(_ s: Unicode.Scalar) -> Bool {
    switch s.properties.generalCategory {
    case .lowercaseLetter, .otherLetter, .modifierLetter, .nonspacingMark, .spacingMark,
      .decimalNumber:
      return true
    default:
      return false
    }
  }

  /// `\p{M}`.
  private static func isMark(_ s: Unicode.Scalar) -> Bool {
    switch s.properties.generalCategory {
    case .nonspacingMark, .spacingMark, .enclosingMark: return true
    default: return false
    }
  }

  private static func validULabel(_ label: String) -> Bool {
    let runes = Array(label.unicodeScalars)
    if runes.isEmpty || runes.allSatisfy({ $0.value < 0x80 }) { return false }
    for s in runes {
      if s.value < 0x80 {
        if !isLdh(s.value) { return false }
      } else {
        if isMapped(s.value) { return false }
        if !isAllowedUnicode(s) { return false }
      }
    }
    if isMark(runes[0]) { return false }
    if runes.first!.value == 0x2D || runes.last!.value == 0x2D { return false }
    if runes.count >= 4 && runes[2].value == 0x2D && runes[3].value == 0x2D { return false }
    return true
  }

  static func toALabel(_ uLabel: String) -> String? {
    if !validULabel(uLabel) { return nil }
    guard let encoded = Punycode.encode(uLabel) else { return nil }
    let aLabel = "xn--" + encoded
    return aLabel.utf16.count > maxLabelLength ? nil : aLabel
  }

  static func toULabel(_ aLabel: String) -> String? {
    if !aLabel.hasPrefix("xn--") || aLabel.utf16.count > maxLabelLength { return nil }
    let body = String(aLabel.dropFirst(4))
    guard let unicode = Punycode.decode(body) else { return nil }
    if !validULabel(unicode) { return nil }
    if Punycode.encode(unicode) != body { return nil }
    return unicode
  }

  private static func isLdhLabel(_ s: String) -> Bool {
    // ^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$
    let v = s.unicodeScalars.map { $0.value }
    guard let first = v.first, let last = v.last else { return false }
    func alnum(_ c: UInt32) -> Bool { (0x61...0x7A).contains(c) || (0x30...0x39).contains(c) }
    if !alnum(first) || !alnum(last) { return false }
    return v.allSatisfy(isLdh)
  }

  private static func normalizeLabel(_ label: String) -> String? {
    if label.isEmpty { return nil }
    var lowered = String.UnicodeScalarView()
    for s in label.unicodeScalars {
      if (0x41...0x5A).contains(s.value) {
        lowered.append(Unicode.Scalar(s.value + 0x20)!)
      } else {
        lowered.append(s)
      }
    }
    let text = String(lowered)
    if text.utf16.contains(where: { $0 >= 0x80 }) { return toALabel(text) }
    if text.utf16.count > maxLabelLength || !isLdhLabel(text) { return nil }
    let units = Array(text.utf16)
    if units.count >= 4 && units[2] == 0x2D && units[3] == 0x2D {
      return toULabel(text) == nil ? nil : text
    }
    return text
  }

  /// `^(?:[0-9]+|0x[0-9a-f]*)$`.
  static func isNumericLabel(_ label: String) -> Bool {
    let v = Array(label.unicodeScalars.map { $0.value })
    if v.isEmpty { return false }
    if v.allSatisfy({ (0x30...0x39).contains($0) }) { return true }
    if v.count >= 2 && v[0] == 0x30 && v[1] == 0x78 {
      return v.dropFirst(2).allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }
    return false
  }

  /// `isPublicLookingHost` of domain_allowlist.dart: [normalized] has at
  /// least two labels and no special-use top label.
  static func isPublicLookingHost(_ normalized: String) -> Bool {
    let labels = normalized.split(separator: ".", omittingEmptySubsequences: false)
    return labels.count >= 2 && !specialUseNames.contains(String(labels.last!))
  }

  /// Lowercase ASCII with A-labels and no trailing dot, or nil: exactly
  /// `normalizeHostName` of host_name.dart.
  static func normalizeHostName(_ host: String) -> String? {
    if host.isEmpty || host.utf16.count > maxNameLength * 4 { return nil }
    if host.unicodeScalars.contains(where: { structural.contains($0.value) }) { return nil }
    var name = host
    if name.hasSuffix(".") { name.removeLast() }
    if name.isEmpty { return nil }
    var out: [String] = []
    // Keeps empty segments, like Dart's String.split.
    for label in name.split(separator: ".", omittingEmptySubsequences: false) {
      guard let n = normalizeLabel(String(label)) else { return nil }
      out.append(n)
    }
    if isNumericLabel(out.last!) { return nil }
    let result = out.joined(separator: ".")
    return result.utf16.count > maxNameLength ? nil : result
  }
}

/// One allowlist entry as Dart sends it (`DomainPattern.toString()`).
/// [isAnyHost] is the entry `*` (any public website, plugin API 1.3): [host]
/// is then empty.
struct AllowlistPattern: Equatable {
  /// `anyHostPermission` in domain_allowlist.dart.
  static let anyHost = "*"

  let host: String
  let isWildcard: Bool
  var isAnyHost = false

  /// `DomainPattern.matches`: [normalizedHost] is already normalised. A
  /// wildcard matches exactly one more label, never the bare domain and
  /// never a deeper name, and never a name that merely ends in the text.
  /// `*` checks the shape a named entry gives by itself: no single label,
  /// no special-use name, no `.test` name (an IP address has no normal form).
  func matches(_ normalizedHost: String) -> Bool {
    if isAnyHost {
      return HostRules.isPublicLookingHost(normalizedHost) && !normalizedHost.hasSuffix(".test")
    }
    if !isWildcard { return normalizedHost == host }
    let suffix = "." + host
    if !normalizedHost.hasSuffix(suffix) { return false }
    let label = normalizedHost.dropLast(suffix.count)
    return !label.isEmpty && !label.contains(".")
  }

  var text: String { isAnyHost ? Self.anyHost : isWildcard ? "*." + host : host }

  /// The pattern [text]: exactly `*`, or a named entry, which must already be in the normal form the Dart
  /// allowlist records (lowercase A-labels, `*.` only as the whole first
  /// label, at least two labels, no special-use top label). Nil for
  /// anything else: the engine never repairs a pattern.
  static func parse(_ text: String) -> AllowlistPattern? {
    if text == anyHost { return AllowlistPattern(host: "", isWildcard: false, isAnyHost: true) }
    let wildcard = text.hasPrefix("*.")
    let rest = wildcard ? String(text.dropFirst(2)) : text
    guard let normalized = HostRules.normalizeHostName(rest), normalized == rest else { return nil }
    if !HostRules.isPublicLookingHost(normalized) { return nil }
    return AllowlistPattern(host: normalized, isWildcard: wildcard)
  }
}

/// The allowlist of one transfer. The Dart parser also refuses public
/// suffixes (`com`, `co.uk`), which needs the public suffix list; that list
/// is not ported (as on Android): patterns reach this engine only from Dart
/// (`DomainAllowlist.patterns`, already validated) and [parse] re-checks
/// every rule that needs no table.
struct Allowlist {
  let patterns: [AllowlistPattern]

  func allowsHost(_ host: String) -> Bool { checkedHost(host) != nil }

  /// The normalised host when allowed, else nil.
  func checkedHost(_ host: String) -> String? {
    guard let normalized = HostRules.normalizeHostName(host) else { return nil }
    return patterns.contains(where: { $0.matches(normalized) }) ? normalized : nil
  }

  /// `DomainAllowlist.namesHost`: an entry other than `*` covers [host].
  func namesHost(_ host: String) -> Bool {
    guard let normalized = HostRules.normalizeHostName(host) else { return false }
    return patterns.contains(where: { !$0.isAnyHost && $0.matches(normalized) })
  }

  /// Nil when any entry is not a valid, normalised pattern or repeats.
  static func parse(_ texts: [String]) -> Allowlist? {
    if texts.count > TransferLimits.maxAllowlistPatterns { return nil }
    var out: [AllowlistPattern] = []
    var seen = Set<String>()
    for t in texts {
      guard let p = AllowlistPattern.parse(t), seen.insert(p.text).inserted else { return nil }
      out.append(p)
    }
    return Allowlist(patterns: out)
  }
}

/// RFC 3492, a port of golpo_core's `punycode.dart` (via `HostRules.kt`).
enum Punycode {
  private static let base = 36
  private static let tMin = 1
  private static let tMax = 26
  private static let skew = 38
  private static let damp = 700
  private static let initialBias = 72
  private static let initialN = 0x80
  private static let delimiter = 0x2D
  private static let maxInt = 0x7FFF_FFFF

  private static func adapt(_ delta: Int, _ numPoints: Int, _ firstTime: Bool) -> Int {
    var d = firstTime ? delta / damp : delta >> 1
    d += d / numPoints
    var k = 0
    while d > ((base - tMin) * tMax) >> 1 {
      d /= base - tMin
      k += base
    }
    return k + (base - tMin + 1) * d / (d + skew)
  }

  private static func digitToChar(_ d: Int) -> Int { d < 26 ? 0x61 + d : 0x30 + d - 26 }

  private static func charToDigit(_ c: Int) -> Int? {
    switch c {
    case 0x30...0x39: return c - 0x30 + 26
    case 0x41...0x5A: return c - 0x41
    case 0x61...0x7A: return c - 0x61
    default: return nil
    }
  }

  private static func isScalar(_ c: Int) -> Bool { c >= 0 && c <= 0x10FFFF && (c < 0xD800 || c > 0xDFFF) }

  private static func threshold(_ k: Int, _ bias: Int) -> Int {
    if k <= bias { return tMin }
    if k >= bias + tMax { return tMax }
    return k - bias
  }

  private static func string(_ codes: [Int]) -> String? {
    var view = String.UnicodeScalarView()
    for c in codes {
      guard let s = Unicode.Scalar(UInt32(c)) else { return nil }
      view.append(s)
    }
    return String(view)
  }

  static func encode(_ input: String) -> String? {
    let cps = input.unicodeScalars.map { Int($0.value) }
    var out: [Int] = cps.filter { $0 < 0x80 }
    let basicCount = out.count
    var handled = basicCount
    if basicCount > 0 { out.append(delimiter) }
    var n = initialN
    var delta = 0
    var bias = initialBias
    while handled < cps.count {
      var m = maxInt
      for c in cps where c >= n && c < m { m = c }
      if m - n > (maxInt - delta) / (handled + 1) { return nil }
      delta += (m - n) * (handled + 1)
      n = m
      for c in cps {
        if c < n {
          delta += 1
          if delta > maxInt { return nil }
        }
        if c == n {
          var q = delta
          var k = base
          while true {
            let t = threshold(k, bias)
            if q < t { break }
            out.append(digitToChar(t + (q - t) % (base - t)))
            q = (q - t) / (base - t)
            k += base
          }
          out.append(digitToChar(q))
          bias = adapt(delta, handled + 1, handled == basicCount)
          delta = 0
          handled += 1
        }
      }
      delta += 1
      n += 1
    }
    return string(out)
  }

  static func decode(_ input: String) -> String? {
    let units = input.utf16.map { Int($0) }
    if units.contains(where: { $0 >= 0x80 }) { return nil }
    let b = units.lastIndex(of: delimiter) ?? -1
    var out: [Int] = b > 0 ? Array(units[0..<b]) : []
    var n = initialN
    var i = 0
    var bias = initialBias
    var pos = b > 0 ? b + 1 : 0
    while pos < units.count {
      let oldI = i
      var w = 1
      var k = base
      while true {
        if pos >= units.count { return nil }
        guard let digit = charToDigit(units[pos]) else { return nil }
        pos += 1
        if digit > (maxInt - i) / w { return nil }
        i += digit * w
        let t = threshold(k, bias)
        if digit < t { break }
        if w > maxInt / (base - t) { return nil }
        w *= base - t
        k += base
      }
      let length = out.count + 1
      bias = adapt(i - oldI, length, oldI == 0)
      if i / length > maxInt - n { return nil }
      n += i / length
      i %= length
      if !isScalar(n) || n < initialN { return nil }
      out.insert(n, at: i)
      i += 1
    }
    return string(out)
  }
}

// MARK: - Addresses

/// Which resolved or connected addresses a transfer may use: a port of
/// golpo_core's `classifyAddress` on the address bytes only, never on text.
/// IPv6 is fail-closed (only global unicast `2000::/3` can be public) and
/// the forms that carry an IPv4 address (IPv4-mapped, IPv4-compatible,
/// NAT64 well-known and local-use, 6to4, Teredo) are judged by the embedded
/// address. The names are the Dart enum's.
enum AddressCategory: String {
  case `public`, unspecified, loopback, `private`, sharedAddressSpace, linkLocal, multicast,
    broadcast, documentation, benchmarking, reserved

  var isPublic: Bool { self == .public }
}

enum AddressRules {
  private struct Block {
    let network: UInt32
    let length: Int
    let category: AddressCategory
  }

  /// `_v4Blocks`, in the same order (most specific first where they nest).
  private static let v4Blocks: [Block] = [
    Block(network: 0x0000_0000, length: 8, category: .unspecified),
    Block(network: 0x0A00_0000, length: 8, category: .private),
    Block(network: 0x6440_0000, length: 10, category: .sharedAddressSpace),
    Block(network: 0x7F00_0000, length: 8, category: .loopback),
    Block(network: 0xA9FE_0000, length: 16, category: .linkLocal),
    Block(network: 0xAC10_0000, length: 12, category: .private),
    Block(network: 0xC000_0200, length: 24, category: .documentation),
    Block(network: 0xC000_0000, length: 24, category: .reserved),
    Block(network: 0xC058_6300, length: 24, category: .reserved),
    Block(network: 0xC0A8_0000, length: 16, category: .private),
    Block(network: 0xC612_0000, length: 15, category: .benchmarking),
    Block(network: 0xC633_6400, length: 24, category: .documentation),
    Block(network: 0xCB00_7100, length: 24, category: .documentation),
    Block(network: 0xE000_0000, length: 4, category: .multicast),
    Block(network: 0xFFFF_FFFF, length: 32, category: .broadcast),
    Block(network: 0xF000_0000, length: 4, category: .reserved),
  ]

  /// By length: 4 bytes IPv4, 16 bytes IPv6, anything else reserved.
  static func classify(_ raw: [UInt8]) -> AddressCategory {
    switch raw.count {
    case 4: return v4(raw, 0)
    case 16: return v6(raw)
    default: return .reserved
    }
  }

  /// Address text (numeric only, never a lookup) as bytes, or nil.
  static func parse(_ text: String) -> [UInt8]? {
    var v4 = in_addr()
    if inet_pton(AF_INET, text, &v4) == 1 {
      return withUnsafeBytes(of: &v4) { Array($0) }
    }
    var v6 = in6_addr()
    if inet_pton(AF_INET6, text, &v6) == 1 {
      return withUnsafeBytes(of: &v6) { Array($0) }
    }
    return nil
  }

  /// [classify] of address text; text that is not an address is reserved
  /// (never public).
  static func classify(text: String) -> AddressCategory {
    // A scope id (`fe80::1%en0`) is not part of the address.
    let bare = text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? text
    guard let raw = parse(bare) else { return .reserved }
    return classify(raw)
  }

  private static func v4(_ b: [UInt8], _ offset: Int) -> AddressCategory {
    let v =
      (UInt32(b[offset]) << 24) | (UInt32(b[offset + 1]) << 16) | (UInt32(b[offset + 2]) << 8)
      | UInt32(b[offset + 3])
    for block in v4Blocks {
      let mask: UInt32 = block.length == 0 ? 0 : ~UInt32(0) << UInt32(32 - block.length)
      if v & mask == block.network { return block.category }
    }
    return .public
  }

  private static func v4Of(_ b: [UInt8], _ i0: Int, _ i1: Int, _ i2: Int, _ i3: Int)
    -> AddressCategory
  {
    v4([b[i0], b[i1], b[i2], b[i3]], 0)
  }

  private static func zero(_ b: [UInt8], _ from: Int, _ to: Int) -> Bool {
    b[from..<to].allSatisfy { $0 == 0 }
  }

  private static func worst(_ categories: [AddressCategory]) -> AddressCategory {
    categories.first(where: { !$0.isPublic }) ?? .public
  }

  private static func v6(_ b: [UInt8]) -> AddressCategory {
    if zero(b, 0, 15) {
      if b[15] == 0 { return .unspecified }
      if b[15] == 1 { return .loopback }
    }
    if zero(b, 0, 10) && ((b[10] == 0 && b[11] == 0) || (b[10] == 0xFF && b[11] == 0xFF)) {
      return v4(b, 12)
    }
    let w0 = (Int(b[0]) << 8) | Int(b[1])
    let w1 = (Int(b[2]) << 8) | Int(b[3])
    let w2 = (Int(b[4]) << 8) | Int(b[5])
    if w0 == 0x0064 && w1 == 0xFF9B && zero(b, 4, 12) { return v4(b, 12) }
    if w0 == 0x0064 && w1 == 0xFF9B && w2 == 0x0001 {
      let layouts = [
        v4Of(b, 6, 7, 9, 10),
        v4Of(b, 7, 9, 10, 11),
        v4Of(b, 9, 10, 11, 12),
        v4Of(b, 12, 13, 14, 15),
      ].filter { $0 != .unspecified }
      return layouts.isEmpty ? .unspecified : worst(layouts)
    }
    if b[0] == 0xFF { return .multicast }
    if b[0] == 0xFE && (b[1] & 0xC0) == 0x80 { return .linkLocal }
    if b[0] == 0xFE && (b[1] & 0xC0) == 0xC0 { return .private }
    if (b[0] & 0xFE) == 0xFC { return .private }
    if (b[0] & 0xE0) != 0x20 { return .reserved }
    if w0 == 0x2001 && w1 == 0x0DB8 { return .documentation }
    if w0 == 0x3FFF && (w1 & 0xF000) == 0x0000 { return .documentation }
    if w0 == 0x2001 && w1 == 0x0002 && w2 == 0x0000 { return .benchmarking }
    if w0 == 0x2001 && (w1 & 0xFFF0) == 0x0010 { return .reserved }
    if w0 == 0x2001 && (w1 & 0xFFF0) == 0x0020 { return .reserved }
    if w0 == 0x2002 { return v4(b, 2) }
    if w0 == 0x2001 && w1 == 0x0000 {
      let client = (12..<16).map { b[$0] ^ 0xFF }
      return worst([v4(b, 4), v4(client, 0)])
    }
    return .public
  }
}

// MARK: - URLs

/// A URL that passed [UrlRules.check]: request [url] (its host replaced by
/// the normalised [host], no port, no fragment) and nothing else.
struct CheckedTarget {
  let url: URL
  let host: String
}

enum UrlDecision {
  case allowed(CheckedTarget)
  case refused(String)
}

/// The URL half of the per-hop policy, the native twin of
/// `SecureTransferPolicy.urlRefusal` plus `DomainAllowlist.checkedUri`:
/// `https`, an authority, no userinfo, the default port, not an IP literal,
/// the host on the allowlist after normalisation.
///
/// The authority is read by this code, not by Foundation (whose URL parser
/// changed in iOS 17), so every OS version reads a URL the same way. Fail
/// closed as on Android (vectors marked `native` in the fixture): text with
/// a backslash, whitespace or a control character is unreadable, and a host
/// that is percent-encoded or not plain ASCII is refused.
enum UrlRules {
  private static func ambiguous(_ s: Unicode.Scalar) -> Bool {
    let v = s.value
    return v == 0x5C || v == 0x20 || (0x09...0x0D).contains(v) || v < 0x20 || v == 0x7F
  }

  /// Splits URL text into (scheme, authority or nil, rest from the path on).
  /// Nil when the text is unreadable.
  private static func split(_ text: String) -> (scheme: String, authority: String?, rest: String)? {
    if text.utf16.count > TransferLimits.urlMaxLength * 2 { return nil }
    if text.unicodeScalars.contains(where: ambiguous) { return nil }
    guard let colon = text.firstIndex(of: ":") else { return nil }
    let scheme = String(text[..<colon])
    guard let first = scheme.unicodeScalars.first,
      CharacterSet.letters.contains(first), first.isASCII,
      scheme.unicodeScalars.allSatisfy({
        $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "+.-".unicodeScalars.contains($0))
      })
    else { return nil }
    let afterScheme = text[text.index(after: colon)...]
    guard afterScheme.hasPrefix("//") else { return (scheme, nil, String(afterScheme)) }
    let authorityStart = afterScheme.index(afterScheme.startIndex, offsetBy: 2)
    let tail = afterScheme[authorityStart...]
    let end = tail.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? tail.endIndex
    return (scheme, String(tail[..<end]), String(tail[end...]))
  }

  /// Whether [text] is readable URL text at all (for `invalid` at start).
  static func readable(_ text: String) -> Bool { split(text) != nil }

  static func check(_ text: String, allowlist: Allowlist) -> UrlDecision {
    guard let parts = split(text) else { return .refused("an unreadable link") }
    if parts.scheme.lowercased() != "https" { return .refused("not an https link") }
    guard let authority = parts.authority, !authority.isEmpty else {
      return .refused("not an https link")
    }
    if authority.contains("@") { return .refused("a link with credentials") }
    if authority.hasPrefix("[") { return .refused("a link to an address instead of a host name") }
    var host = authority
    if let colon = authority.lastIndex(of: ":") {
      host = String(authority[..<colon])
      let portText = authority[authority.index(after: colon)...]
      if !portText.isEmpty {
        guard portText.allSatisfy({ $0.isASCII && $0.isNumber }), portText.count <= 5,
          Int(portText) == TransferLimits.httpsPort
        else { return .refused("a link to a non-default port") }
      }
    }
    if host.isEmpty { return .refused("not an https link") }
    if host.contains(":") { return .refused("a link to an address instead of a host name") }
    if host.contains("%") || host.unicodeScalars.contains(where: { !$0.isASCII }) {
      return .refused("a host not on the plugin's allowlist")
    }
    if looksLikeIpv4(host) { return .refused("a link to an address instead of a host name") }
    guard let checked = allowlist.checkedHost(host) else {
      return .refused("a host not on the plugin's allowlist")
    }
    var rest = parts.rest
    if let hash = rest.firstIndex(of: "#") { rest = String(rest[..<hash]) }
    if rest.isEmpty || rest.hasPrefix("?") { rest = "/" + rest }
    guard let url = URL(string: "https://" + checked + encodeIllegal(rest)) else {
      return .refused("an unreadable link")
    }
    return .allowed(CheckedTarget(url: url, host: checked))
  }

  /// `looksLikeIpLiteral` for the IPv4 side: the last label numeric.
  private static func looksLikeIpv4(_ host: String) -> Bool {
    var t = host.lowercased()
    if t.hasSuffix(".") { t.removeLast() }
    if t.isEmpty { return false }
    let last = t.split(separator: ".", omittingEmptySubsequences: false).last.map(String.init) ?? t
    return HostRules.isNumericLabel(last)
  }

  /// Percent-encodes (UTF-8) what URL parsers encode for you in a path or
  /// query: non-ASCII and `"<>^`{|}`.
  private static func encodeIllegal(_ text: String) -> String {
    var out = ""
    for s in text.unicodeScalars {
      if s.isASCII && !"\"<>^`{|}".unicodeScalars.contains(s) {
        out.unicodeScalars.append(s)
      } else {
        for byte in String(s).utf8 { out += String(format: "%%%02X", byte) }
      }
    }
    return out
  }

  /// The normalised host of an already checked https URL, or nil.
  static func host(of url: URL, allowlist: Allowlist) -> String? {
    if case .allowed(let t) = check(url.absoluteString, allowlist: allowlist) { return t.host }
    return nil
  }
}

// MARK: - Headers

/// Header rules of the plugin contract (`readDownloadHeaders`), re-checked.
enum HeaderRules {
  /// `forbiddenDownloadHeaders`.
  static let forbidden: Set<String> = [
    "accept-encoding", "connection", "content-length", "expect", "host",
    "http2-settings", "if-match", "if-modified-since", "if-none-match",
    "if-range", "if-unmodified-since", "keep-alive", "range", "te", "trailer",
    "transfer-encoding", "upgrade",
  ]

  /// Headers the engine itself sets; never a descriptor header.
  static let own: Set<String> = ["range", "if-range", "accept-encoding"]

  private static let tokenChars = Set("!#$%&'*+-.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".unicodeScalars.map { $0.value })

  private static func isToken(_ s: String) -> Bool {
    !s.isEmpty && s.unicodeScalars.allSatisfy { tokenChars.contains($0.value) }
  }

  /// `^[\x21-\x7E](?:[\x20-\x7E]*[\x21-\x7E])?$`.
  private static func isValue(_ s: String) -> Bool {
    let v = s.unicodeScalars.map { $0.value }
    guard let first = v.first, let last = v.last else { return false }
    return (0x21...0x7E).contains(first) && (0x21...0x7E).contains(last)
      && v.allSatisfy { (0x20...0x7E).contains($0) }
  }

  /// Lower-case names to values; throws on anything the contract refuses.
  static func check(_ headers: [String: String]) throws -> [String: String] {
    if headers.count > TransferLimits.maxHeaders { throw InvalidTransferSpec("too many headers") }
    var out: [String: String] = [:]
    for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
      if name.utf16.count > TransferLimits.headerNameMaxLength || !isToken(name) {
        throw InvalidTransferSpec("bad header name")
      }
      let lower = name.lowercased()
      if forbidden.contains(lower) || lower.hasPrefix("proxy-") {
        throw InvalidTransferSpec("forbidden header")
      }
      if value.utf16.count > TransferLimits.headerValueMaxLength || !isValue(value) {
        throw InvalidTransferSpec("bad header value")
      }
      if out.updateValue(value, forKey: lower) != nil { throw InvalidTransferSpec("duplicate header") }
    }
    return out
  }

  /// An `ETag` or `Last-Modified` value safe to send back in `If-Range`.
  static func checkValidator(_ v: String?) throws -> String? {
    guard let v = v else { return nil }
    if validator(v) == nil { throw InvalidTransferSpec("bad validator") }
    return v
  }

  /// [v] when it is a printable ASCII validator within the limit, else nil
  /// (for validators read from a response).
  static func validator(_ v: String?) -> String? {
    guard let v = v, !v.isEmpty, v.utf16.count <= TransferLimits.validatorMaxLength,
      v.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) })
    else { return nil }
    return v
  }
}

/// `transferRetryDelay` of golpo_core, in seconds; nil when no retry is left
/// or the server asks for a wait over the limit.
func transferRetryDelay(retry: Int, retryAfter: TimeInterval? = nil) -> TimeInterval? {
  if retry < 1 || retry > TransferLimits.maxTransferRetries { return nil }
  var backoff = TransferLimits.retryBaseSeconds
  for _ in 1..<retry {
    backoff *= 2
    if backoff >= TransferLimits.retryMaxDelaySeconds {
      backoff = TransferLimits.retryMaxDelaySeconds
      break
    }
  }
  guard let after = retryAfter, after > backoff else { return backoff }
  return after > TransferLimits.maxRetryAfterSeconds ? nil : after
}
