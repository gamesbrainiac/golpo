/// Which resolved addresses a plugin fetch may connect to (task 3.3 of
/// add-plugin-runtime; design D5 step 2; plugin-host-api spec, "Fetch
/// redirect and address safety").
///
/// Classification works on the address bytes only ([InternetAddress.rawAddress]),
/// never on text, so no textual spelling (decimal, octal or hex IPv4,
/// mixed-case hex, zone ids, brackets) can change the verdict; text is only
/// accepted by [classifyAddressText], which parses strictly and refuses
/// anything it cannot parse.
///
/// IPv4 is checked against a block list of every special-purpose range that
/// is not globally reachable. IPv6 is checked fail-closed: only global
/// unicast (`2000::/3`) can be public at all, minus its special-purpose
/// blocks; everything outside it is refused, except the forms that carry an
/// IPv4 address, which are judged by that embedded address:
///
/// | Form | Embedded IPv4 |
/// | --- | --- |
/// | IPv4-mapped `::ffff:0:0/96` | last 32 bits |
/// | IPv4-compatible `::/96` (deprecated; `::` and `::1` land in `0.0.0.0/8`) | last 32 bits |
/// | NAT64 well-known `64:ff9b::/96` | last 32 bits |
/// | NAT64 local-use `64:ff9b:1::/48` | every RFC 6052 layout (/48, /56, /64, /96) not landing in `0.0.0.0/8`; refused if any is not public |
/// | 6to4 `2002::/16` | bits 16-47 |
/// | Teredo `2001::/32` | server (bits 32-63) and client (last 32 bits, inverted); refused if either is not public |
library;

import 'dart:io';

/// Why an address is or is not reachable by plugin code.
enum AddressCategory {
  /// A globally reachable unicast address.
  public,

  /// `0.0.0.0/8`, `::/128`.
  unspecified,

  /// `127.0.0.0/8`, `::1/128`.
  loopback,

  /// RFC 1918 (`10/8`, `172.16/12`, `192.168/16`) and RFC 4193 unique
  /// local IPv6 (`fc00::/7`), plus deprecated site-local `fec0::/10`.
  private,

  /// Carrier-grade NAT shared address space, `100.64.0.0/10` (RFC 6598).
  sharedAddressSpace,

  /// `169.254.0.0/16`, `fe80::/10`.
  linkLocal,

  /// `224.0.0.0/4`, `ff00::/8`.
  multicast,

  /// The limited broadcast address `255.255.255.255`.
  broadcast,

  /// `192.0.2/24`, `198.51.100/24`, `203.0.113/24`, `2001:db8::/32`,
  /// `3fff::/20`.
  documentation,

  /// `198.18.0.0/15`, `2001:2::/48`.
  benchmarking,

  /// Everything else that is not public: `192.0.0.0/24` (IETF protocol
  /// assignments), `192.88.99.0/24` (former 6to4 relay anycast),
  /// `240.0.0.0/4`, ORCHID `2001:10::/28` and `2001:20::/28`, discard-only
  /// `100::/64`, and every IPv6 address outside `2000::/3` that is not one
  /// of the IPv4-carrying forms.
  reserved;

  /// Whether a plugin fetch may connect to an address of this category.
  bool get isPublic => this == public;
}

/// The category of [address]; for an IPv6 form that carries an IPv4 address
/// (see the library comment), the category of the embedded address (the
/// first non-public one where several are checked). Unix-domain and
/// malformed addresses are [AddressCategory.reserved].
AddressCategory classifyAddress(InternetAddress address) {
  final raw = address.rawAddress;
  return switch (address.type) {
    InternetAddressType.IPv4 when raw.length == 4 => _classifyV4(raw),
    InternetAddressType.IPv6 when raw.length == 16 => _classifyV6(raw),
    _ => AddressCategory.reserved,
  };
}

/// Whether a plugin fetch may connect to [address].
bool isPublicAddress(InternetAddress address) =>
    classifyAddress(address).isPublic;

/// [classifyAddress] for address text, as test vectors give it. Accepts
/// only what [InternetAddress.tryParse] parses (dotted-quad IPv4 and RFC
/// 4291 IPv6 text, optionally in brackets, with an optional `%zone`, which
/// is ignored); anything else, including the IPv4 shorthands URL parsers
/// accept (`127.1`, `0x7f.0.0.1`, `2130706433`), is
/// [AddressCategory.reserved], so unparseable text is never public.
AddressCategory classifyAddressText(String text) {
  var t = text;
  if (t.startsWith('[') && t.endsWith(']')) t = t.substring(1, t.length - 1);
  final zone = t.indexOf('%');
  if (zone >= 0) {
    if (!t.contains(':')) return AddressCategory.reserved;
    t = t.substring(0, zone);
  }
  if (!_strictAddressText.hasMatch(t)) return AddressCategory.reserved;
  final parsed = InternetAddress.tryParse(t);
  if (parsed == null) return AddressCategory.reserved;
  if (parsed.type == InternetAddressType.IPv4 && !_dottedQuad.hasMatch(t)) {
    return AddressCategory.reserved;
  }
  return classifyAddress(parsed);
}

final _strictAddressText = RegExp(r'^[0-9A-Fa-f:.]+$');

/// Four decimal octets without leading zeros (which some parsers read as
/// octal).
final _dottedQuad = RegExp(
  r'^(?:(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}'
  r'(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$',
);

/// `(network, prefix length, category)` for IPv4, most specific first
/// where ranges nest.
const List<(int, int, AddressCategory)> _v4Blocks = [
  (0x00000000, 8, AddressCategory.unspecified), // 0.0.0.0/8
  (0x0A000000, 8, AddressCategory.private), // 10.0.0.0/8
  (0x64400000, 10, AddressCategory.sharedAddressSpace), // 100.64.0.0/10
  (0x7F000000, 8, AddressCategory.loopback), // 127.0.0.0/8
  (0xA9FE0000, 16, AddressCategory.linkLocal), // 169.254.0.0/16
  (0xAC100000, 12, AddressCategory.private), // 172.16.0.0/12
  (0xC0000200, 24, AddressCategory.documentation), // 192.0.2.0/24
  (0xC0000000, 24, AddressCategory.reserved), // 192.0.0.0/24
  (0xC0586300, 24, AddressCategory.reserved), // 192.88.99.0/24
  (0xC0A80000, 16, AddressCategory.private), // 192.168.0.0/16
  (0xC6120000, 15, AddressCategory.benchmarking), // 198.18.0.0/15
  (0xC6336400, 24, AddressCategory.documentation), // 198.51.100.0/24
  (0xCB007100, 24, AddressCategory.documentation), // 203.0.113.0/24
  (0xE0000000, 4, AddressCategory.multicast), // 224.0.0.0/4
  (0xFFFFFFFF, 32, AddressCategory.broadcast), // 255.255.255.255/32
  (0xF0000000, 4, AddressCategory.reserved), // 240.0.0.0/4
];

AddressCategory _classifyV4(List<int> b, [int offset = 0]) {
  final v =
      (b[offset] << 24) |
      (b[offset + 1] << 16) |
      (b[offset + 2] << 8) |
      b[offset + 3];
  for (final (network, length, category) in _v4Blocks) {
    final mask = (0xFFFFFFFF << (32 - length)) & 0xFFFFFFFF;
    if (v & mask == network) return category;
  }
  return AddressCategory.public;
}

AddressCategory _v4Of(List<int> b, int i0, int i1, int i2, int i3) =>
    _classifyV4([b[i0], b[i1], b[i2], b[i3]]);

bool _zero(List<int> b, int from, int to) {
  for (var i = from; i < to; i++) {
    if (b[i] != 0) return false;
  }
  return true;
}

/// The first non-public category among [categories], or public.
AddressCategory _worst(Iterable<AddressCategory> categories) {
  for (final c in categories) {
    if (!c.isPublic) return c;
  }
  return AddressCategory.public;
}

AddressCategory _classifyV6(List<int> b) {
  // ::/128 and ::1/128 first, so they keep their own names.
  if (_zero(b, 0, 15)) {
    if (b[15] == 0) return AddressCategory.unspecified;
    if (b[15] == 1) return AddressCategory.loopback;
  }
  // IPv4-compatible ::/96 and IPv4-mapped ::ffff:0:0/96.
  if (_zero(b, 0, 10) &&
      ((b[10] == 0 && b[11] == 0) || (b[10] == 0xFF && b[11] == 0xFF))) {
    return _classifyV4(b, 12);
  }
  final w0 = (b[0] << 8) | b[1];
  final w1 = (b[2] << 8) | b[3];
  final w2 = (b[4] << 8) | b[5];
  // NAT64 well-known prefix 64:ff9b::/96.
  if (w0 == 0x0064 && w1 == 0xFF9B && _zero(b, 4, 12)) {
    return _classifyV4(b, 12);
  }
  // NAT64 local-use prefix 64:ff9b:1::/48 (RFC 8215): the operator picks
  // the prefix length inside it, so every RFC 6052 layout is checked (byte
  // 8 is the reserved "u" octet) and the address is refused if any of them
  // embeds a non-public IPv4 address. A layout that yields 0.0.0.0/8 is
  // skipped as "not this layout" (that is where the zero padding of a
  // longer prefix lands, and no translator forwards to 0/8); if every
  // layout yields 0/8 the address is unspecified.
  if (w0 == 0x0064 && w1 == 0xFF9B && w2 == 0x0001) {
    final layouts = [
      _v4Of(b, 6, 7, 9, 10), // /48
      _v4Of(b, 7, 9, 10, 11), // /56
      _v4Of(b, 9, 10, 11, 12), // /64
      _v4Of(b, 12, 13, 14, 15), // /96
    ].where((c) => c != AddressCategory.unspecified).toList();
    return layouts.isEmpty ? AddressCategory.unspecified : _worst(layouts);
  }
  if (b[0] == 0xFF) return AddressCategory.multicast; // ff00::/8
  if (b[0] == 0xFE && (b[1] & 0xC0) == 0x80) {
    return AddressCategory.linkLocal; // fe80::/10
  }
  if (b[0] == 0xFE && (b[1] & 0xC0) == 0xC0) {
    return AddressCategory.private; // fec0::/10, deprecated site-local
  }
  if ((b[0] & 0xFE) == 0xFC) return AddressCategory.private; // fc00::/7
  // Everything else outside global unicast 2000::/3 (including 100::/64
  // discard-only and 5f00::/16 SRv6) is not public.
  if ((b[0] & 0xE0) != 0x20) return AddressCategory.reserved;
  if (w0 == 0x2001 && w1 == 0x0DB8) return AddressCategory.documentation;
  if (w0 == 0x3FFF && (w1 & 0xF000) == 0x0000) {
    return AddressCategory.documentation; // 3fff::/20
  }
  if (w0 == 0x2001 && w1 == 0x0002 && w2 == 0x0000) {
    return AddressCategory.benchmarking; // 2001:2::/48
  }
  if (w0 == 0x2001 && (w1 & 0xFFF0) == 0x0010) {
    return AddressCategory.reserved; // 2001:10::/28 ORCHID
  }
  if (w0 == 0x2001 && (w1 & 0xFFF0) == 0x0020) {
    return AddressCategory.reserved; // 2001:20::/28 ORCHIDv2
  }
  // 6to4 2002::/16: the relay address is bits 16-47.
  if (w0 == 0x2002) return _classifyV4(b, 2);
  // Teredo 2001::/32: server at bits 32-63, client (bit-inverted) at the
  // end.
  if (w0 == 0x2001 && w1 == 0x0000) {
    final client = [for (var i = 12; i < 16; i++) b[i] ^ 0xFF];
    return _worst([_classifyV4(b, 4), _classifyV4(client)]);
  }
  return AddressCategory.public;
}
