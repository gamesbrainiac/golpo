import CryptoKit
import Foundation

// What Dart asks the iOS engine for, validated, and where part files may
// live (add-search-and-downloads task 3.17). Foundation and CryptoKit
// only: compiled for macOS by `make test-ios-rules` too.

/// The canonical spelling of [path]: the deepest existing ancestor through
/// `realpath(3)` (every symlink resolved: on iOS `/var` is a link to
/// `/private/var`, and the container's path differs between launches and
/// app updates), followed by the components that do not exist yet. Both
/// sides of every path comparison go through this, so two spellings of one
/// directory compare equal (the SRD-316 device defect: Android refused every
/// transfer because it compared two spellings of the files directory).
func canonicalPath(_ path: String) -> String {
  var existing = (path as NSString).standardizingPath
  var tail: [String] = []
  let fm = FileManager.default
  while !fm.fileExists(atPath: existing) && existing != "/" && !existing.isEmpty {
    tail.insert((existing as NSString).lastPathComponent, at: 0)
    existing = (existing as NSString).deletingLastPathComponent
  }
  var resolved = existing
  if let real = realpath(existing, nil) {
    resolved = String(cString: real)
    free(real)
  }
  if tail.isEmpty { return resolved }
  return (resolved == "/" ? "" : resolved) + "/" + tail.joined(separator: "/")
}

/// Where part files may live: `<Application Support>/Downloads/<entryId>/
/// <ordinal>.part` and nowhere else (golpo_core's `DownloadPaths` under the
/// storage root path_provider gives Dart on iOS, the application support
/// directory). The engine derives every path itself from the entry id and
/// ordinal, from the CURRENT container at the time of use: no absolute
/// path is ever stored.
struct StagingDirectory {
  /// The downloads directory, canonical.
  let root: String

  init(root: String) { self.root = canonicalPath(root) }

  /// The downloads directory of the current container.
  static func current() throws -> StagingDirectory {
    guard
      let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first
    else { throw InvalidTransferSpec("no application support directory") }
    return StagingDirectory(root: support.appendingPathComponent("Downloads").path)
  }

  static func isSafeSegment(_ s: String) -> Bool {
    let v = s.unicodeScalars
    return !v.isEmpty && v.count <= TransferLimits.maxEntryIdLength
      && v.allSatisfy { c in
        (0x41...0x5A).contains(c.value) || (0x61...0x7A).contains(c.value)
          || (0x30...0x39).contains(c.value) || c == "-" || c == "_"
      }
  }

  func partFile(entryId: String, ordinal: Int) throws -> URL {
    if !Self.isSafeSegment(entryId) { throw InvalidTransferSpec("entry id is not a host-generated id") }
    if ordinal < 0 || ordinal >= TransferLimits.maxFiles { throw InvalidTransferSpec("ordinal out of range") }
    let path = root + "/" + entryId + "/\(ordinal).part"
    let canonical = canonicalPath(path)
    if !contains(canonical) || canonical != path {
      throw InvalidTransferSpec("part file outside the downloads directory")
    }
    return URL(fileURLWithPath: canonical)
  }

  /// Whether [canonical] lies strictly inside [root].
  func contains(_ canonical: String) -> Bool { canonical.hasPrefix(root + "/") }

  /// [claimed] must name the same file as [partFile] of [entryId] and
  /// [ordinal]: absolute, ending in `<entryId>/<ordinal>.part`, no `.` or
  /// `..` segment, and the same canonical file. The container may be
  /// spelled differently (`/var/...` from path_provider, `/private/var/...`
  /// from realpath).
  func checkClaimed(_ claimed: String, entryId: String, ordinal: Int) throws -> URL {
    let expected = try partFile(entryId: entryId, ordinal: ordinal)
    if !claimed.hasPrefix("/") { throw InvalidTransferSpec("part file path is not absolute") }
    let segments = claimed.split(separator: "/", omittingEmptySubsequences: false)
    if segments.contains(where: { $0 == "." || $0 == ".." }) {
      throw InvalidTransferSpec("part file path has dot segments")
    }
    let n = segments.count
    if n < 3 || segments[n - 1] != "\(ordinal).part" || segments[n - 2] != Substring(entryId) {
      throw InvalidTransferSpec("part file is not the engine's own path")
    }
    if canonicalPath(claimed) != expected.path {
      throw InvalidTransferSpec("part file is outside the downloads directory")
    }
    return expected
  }
}

/// One transfer as Dart asked for it, validated. The id is
/// `<entryId>/<ordinal>` (`TransferRequest.id`).
struct TransferSpec {
  let entryId: String
  let ordinal: Int
  /// As Dart sent it (the host already normalised by Dart); checked per hop
  /// by the engine: a refusal there is a policy failure, not invalid input.
  let urlText: String
  let partFile: URL
  let expectedBytes: Int64
  let maxBytesWhenUnknown: Int64?
  /// Lower-case names.
  let headers: [String: String]
  let etag: String?
  let lastModified: String?
  let allowlist: Allowlist
  let unmeteredOnly: Bool
  #if DEBUG
    /// DEBUG COMPILES ONLY (add-reference-plugins task 4.20): the
    /// development hosts the `start` map carried, or nil. Read through
    /// `addressExemption` (`DevHostExemption.swift`).
    var devHosts: DevHostExemption? = nil
  #endif

  var id: String { "\(entryId)/\(ordinal)" }

  /// Whether the size is unknown AND Dart allowed that.
  var unknownSize: Bool { expectedBytes == 0 && maxBytesWhenUnknown != nil }

  /// The most bytes this transfer may write.
  var limit: Int64 { unknownSize ? maxBytesWhenUnknown! : expectedBytes }

  static func sha256Hex(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private static func int64(_ v: Any?) -> Int64? {
    if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.int64Value }
    if let n = v as? Int { return Int64(n) }
    if let n = v as? Int64 { return n }
    return nil
  }

  /// Validates everything in [args] (the `start` call's map). Throws
  /// [InvalidTransferSpec] on a missing or mistyped field, a path that is
  /// not the engine's own, bad headers or validators, sizes outside the
  /// limits, or an allowlist that is not in normal form.
  static func parse(_ args: [String: Any], staging: StagingDirectory) throws -> TransferSpec {
    guard let entryId = args["entryId"] as? String else { throw InvalidTransferSpec("entryId missing") }
    guard let ordinal = int64(args["ordinal"]) else { throw InvalidTransferSpec("ordinal missing") }
    if ordinal < 0 || ordinal >= Int64(TransferLimits.maxFiles) {
      throw InvalidTransferSpec("ordinal out of range")
    }
    if let id = args["id"] as? String, id != "\(entryId)/\(ordinal)" {
      throw InvalidTransferSpec("id does not match")
    }
    guard let urlText = args["url"] as? String else { throw InvalidTransferSpec("url missing") }
    if urlText.utf16.count > TransferLimits.urlMaxLength { throw InvalidTransferSpec("url too long") }
    if !UrlRules.readable(urlText) { throw InvalidTransferSpec("url unreadable") }
    guard let claimed = args["partFile"] as? String else { throw InvalidTransferSpec("partFile missing") }
    let part = try staging.checkClaimed(claimed, entryId: entryId, ordinal: Int(ordinal))
    guard let expected = int64(args["expectedBytes"]) else {
      throw InvalidTransferSpec("expectedBytes missing")
    }
    if expected < 0 || expected > TransferLimits.maxFileBytes {
      throw InvalidTransferSpec("expectedBytes out of range")
    }
    let unknownCap = int64(args["maxBytesWhenUnknown"])
    if let cap = unknownCap, expected != 0 || cap <= 0 || cap > TransferLimits.maxUnknownSizeBytes {
      throw InvalidTransferSpec("maxBytesWhenUnknown out of range")
    }
    var raw: [String: String] = [:]
    if let given = args["headers"] {
      guard let map = given as? [AnyHashable: Any] else { throw InvalidTransferSpec("bad header") }
      for (k, v) in map {
        guard let name = k as? String, let value = v as? String else { throw InvalidTransferSpec("bad header") }
        if raw.updateValue(value, forKey: name) != nil { throw InvalidTransferSpec("duplicate header") }
      }
    }
    let headers = try HeaderRules.check(raw)
    guard let rawAllowlist = args["allowlist"] as? [Any] else { throw InvalidTransferSpec("allowlist missing") }
    var patterns: [String] = []
    for p in rawAllowlist {
      guard let s = p as? String else { throw InvalidTransferSpec("bad allowlist entry") }
      patterns.append(s)
    }
    guard let allowlist = Allowlist.parse(patterns) else {
      throw InvalidTransferSpec("allowlist not in normal form")
    }
    let spec = TransferSpec(
      entryId: entryId,
      ordinal: Int(ordinal),
      urlText: urlText,
      partFile: part,
      expectedBytes: expected,
      maxBytesWhenUnknown: unknownCap,
      headers: headers,
      etag: try HeaderRules.checkValidator(args["etag"] as? String),
      lastModified: try HeaderRules.checkValidator(args["lastModified"] as? String),
      allowlist: allowlist,
      unmeteredOnly: (args["unmeteredOnly"] as? Bool) ?? true)
    #if DEBUG
      // Malformed or missing values: nil, no exemption (never a refusal).
      var dev = spec
      dev.devHosts = DevHostExemptions.parse(args)
      return dev
    #else
      return spec
    #endif
  }
}

/// `<entryId>/<ordinal>` of a host-generated id, or nil.
func splitTransferId(_ id: String) -> (String, Int)? {
  let parts = id.split(separator: "/", omittingEmptySubsequences: false)
  guard parts.count == 2, StagingDirectory.isSafeSegment(String(parts[0])),
    parts[1].count >= 1, parts[1].count <= 3, parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
    let ordinal = Int(parts[1]), ordinal < TransferLimits.maxFiles, "\(parts[0])/\(ordinal)" == id
  else { return nil }
  return (String(parts[0]), ordinal)
}
