/// The address of an AI server as the user typed it, checked before anything
/// is resolved or sent (add-book-summaries design D2).
library;

import 'ai_server_failure.dart';
import 'home_network.dart';

/// A checked base address such as `http://192.168.1.20:11434/v1`.
final class AiServerAddress {
  AiServerAddress._(this.base, this.host);

  /// Checks [typed]. Refused with [AiServerFailure.invalidAddress]: any scheme
  /// but `http` and `https`; user info, a query or a fragment, also empty
  /// ones; a host that is not plain ASCII; and an IPv4 address in any notation
  /// but four plain decimal numbers (`127.1`, `0x7f.0.0.1`, `017700000001`,
  /// `2130706433`), because programs disagree on what those mean. A literal
  /// address outside the home network over plain HTTP is refused with
  /// [AiServerFailure.needsHttps]; a name is judged when it is resolved, for
  /// every connection.
  factory AiServerAddress.parse(String typed) {
    final text = typed.trim();
    final uri = text.length > _maxLength || _forbidden.hasMatch(text)
        ? null
        : Uri.tryParse(text);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 0xFFFF) {
      throw const AiServerException(AiServerFailure.invalidAddress);
    }
    // The zone of a link-local address is percent-encoded in a URL.
    final host = uri.host.replaceFirst('%25', '%');
    final literal = _literalBytes(host);
    if (literal == null && !_isName(host)) {
      throw const AiServerException(AiServerFailure.invalidAddress);
    }
    if (uri.scheme == 'http' &&
        literal != null &&
        !isHomeNetworkAddress(literal)) {
      throw const AiServerException(AiServerFailure.needsHttps);
    }
    return AiServerAddress._(
      uri.replace(path: uri.path.replaceFirst(RegExp(r'/+$'), '')),
      host,
    );
  }

  /// The address without a slash at the end. It is the user's own, for the
  /// settings screen: never put it into a log.
  final Uri base;

  /// The host without brackets; an IPv6 link-local one may end in `%zone`.
  final String host;

  /// Whether requests go over plain HTTP, readable for others on the network.
  bool get isPlainHttp => base.scheme == 'http';

  /// Whether [host] is an IP address and not a name.
  bool get isLiteral => _literalBytes(host) != null;

  /// Scheme, host and port: what a token belongs to (D3).
  String get origin => '${base.scheme}://$host:${base.port}';

  /// The address of [path] below [base], for example `models`.
  Uri endpoint(String path) => base.replace(path: '${base.path}/$path');

  @override
  bool operator ==(Object other) =>
      other is AiServerAddress && other.base == base;

  @override
  int get hashCode => base.hashCode;

  /// Without the address, so that none ends up in a log by accident.
  @override
  String toString() => 'AiServerAddress(hidden)';
}

const _maxLength = 2048;

/// Whitespace, control characters, backslashes, quotes and `@` anywhere, and a
/// percent sign in the host outside brackets: URL parsers disagree on them.
final _forbidden = RegExp(
  '[\\x00-\\x20\\x7f\\\\"<>^`{|}@]|^[a-z]+://[^/\\[]*%',
  caseSensitive: false,
);

final _decimalQuad = RegExp(
  r'^(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?!$)|$)){4}$',
);
final _label = RegExp(r'^[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?$');
final _numberLabel = RegExp(r'^(?:\d+|0x[0-9a-f]*)$');
final _zone = RegExp(r'^[A-Za-z0-9_.-]+$');

/// The bytes of [host] when it is an IP address in its usual notation.
List<int>? _literalBytes(String host) {
  if (_decimalQuad.hasMatch(host)) {
    return [for (final part in host.split('.')) int.parse(part)];
  }
  if (!host.contains(':')) return null;
  final cut = host.indexOf('%');
  try {
    final bytes = Uri.parseIPv6Address(cut < 0 ? host : host.substring(0, cut));
    if (cut < 0) return bytes;
    // Only a link-local address has a zone.
    final linkLocal = bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80;
    return linkLocal && _zone.hasMatch(host.substring(cut + 1)) ? bytes : null;
  } on FormatException {
    return null;
  }
}

/// Whether [host] is a name that no resolver could read as an IPv4 address.
bool _isName(String host) {
  final labels = host.split('.');
  return host.length <= 253 &&
      labels.every(_label.hasMatch) &&
      !_numberLabel.hasMatch(labels.last);
}
