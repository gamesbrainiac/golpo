import Foundation

// A development-only exception to the public-address rule of the iOS
// transfer engine (add-reference-plugins design D9 point 2; task 4.20), the
// twin of Android's `AddressExemption.kt`. This file holds only the hook:
// the one implementation, `DevHostExemption`, exists only in a DEBUG
// compile (`DevHostExemption.swift`, inside `#if DEBUG`). In a release or
// profile compile nothing conforms to this protocol and every
// `addressExemption` is nil, so [PreResolver] and [HopAudit] refuse every
// address that is not public, exactly as before.
//
// Foundation only: compiled for macOS by `make test-ios-rules` too.

protocol AddressExemption {
  /// Whether [address], a resolved address of [host] that is not public,
  /// may be used: only for a listed name and only if it is exactly the
  /// configured address.
  func exempts(host: String, address: [UInt8]) -> Bool

  /// Whether [host] is a listed development name.
  func lists(_ host: String) -> Bool

  /// The refusal text when a listed name resolved to another address.
  func refusal(_ category: AddressCategory) -> String
}

extension AddressExemption {
  /// [exempts(host:address:)] of address text as connection metrics report
  /// it (numeric only, never a lookup; a scope id is never exempt).
  func exempts(host: String, addressText: String) -> Bool {
    guard let raw = AddressRules.parse(addressText) else { return false }
    return exempts(host: host, address: raw)
  }

  /// The verdict on one address that is not public: nil when exempt, else
  /// the refusal (the development text for a listed name).
  func judge(host: String, address: [UInt8], category: AddressCategory, refusal: String) -> String? {
    if exempts(host: host, address: address) { return nil }
    return lists(host) ? self.refusal(category) : refusal
  }
}

extension Allowlist {
  /// The exemption a hop to [host] may use: [exemption] only when an entry
  /// names the host. `*` (any public website) never reaches a development
  /// host.
  func exemption(_ exemption: AddressExemption?, for host: String) -> AddressExemption? {
    namesHost(host) ? exemption : nil
  }
}
