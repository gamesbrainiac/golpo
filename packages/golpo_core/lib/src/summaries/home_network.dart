/// The one exception to HTTPS-only in Golpo (add-book-summaries design D2):
/// which addresses the AI client may talk to over plain HTTP.
///
/// It belongs to the AI client alone. Plugins, downloads and updates keep
/// their HTTPS-only rule; `test/summaries/plain_http_guard_test.dart` fails
/// when any other file names it.
library;

/// Whether [raw], the 4 or 16 bytes of an IP address, is loopback, private or
/// link-local as D2 lists them: `127/8`, `10/8`, `172.16/12`, `192.168/16`,
/// `169.254/16`, `::1`, `fc00::/7` and `fe80::/10`.
///
/// Everything else is refused, also what merely looks local: `0.0.0.0`, the
/// carrier's `100.64/10`, multicast, the old site-local `fec0::/10`, and every
/// IPv6 form that carries an IPv4 address (mapped, compatible, NAT64, 6to4,
/// Teredo), whatever that address is. `classifyAddress` is not used here on
/// purpose: it calls such forms private to refuse them, which would turn into
/// a permission here.
bool isHomeNetworkAddress(List<int> raw) => switch (raw.length) {
  4 =>
    raw[0] == 127 ||
        raw[0] == 10 ||
        (raw[0] == 172 && raw[1] & 0xF0 == 16) ||
        (raw[0] == 192 && raw[1] == 168) ||
        (raw[0] == 169 && raw[1] == 254),
  16 =>
    raw[0] & 0xFE == 0xFC ||
        (raw[0] == 0xFE && raw[1] & 0xC0 == 0x80) ||
        (raw[15] == 1 && raw.take(15).every((b) => b == 0)),
  _ => false,
};
