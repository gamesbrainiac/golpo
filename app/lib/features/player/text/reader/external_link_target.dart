import 'package:golpo_core/golpo_core.dart';

// The one place that decides what a browser will be asked to open for an
// address of a book (add-companion-texts task 2.28, finding TXT-220-3). The
// sheet shows the host from here and the launcher launches the address from
// here, so the user is never shown a host other than the one contacted.
//
// Rule: the host is converted to its ASCII (A-label) form with the core
// encoder ([normalizeHostName], the one the plugin allowlist uses). A host the
// encoder does not accept with certainty is REFUSED (null), never shown: this
// covers look-alike slashes, dots and ats (U+2215, U+2044, U+FF0F, U+3002,
// U+FF20 ...), invisible characters, labels that fail IDNA, odd IPv4
// notations, IPv6 literals, trailing dots, percent-escapes of ASCII and
// decomposed (non-NFC) accents. A plain dotted-decimal IPv4 address is kept.

/// What the browser will be asked to open, and how it was written.
final class ResolvedExternalLink {
  const ResolvedExternalLink({
    required this.info,
    required this.launchUri,
    required this.host,
    required this.writtenHost,
  });

  /// The classification of the written address (flags for warnings).
  final ExternalLinkInfo info;

  /// Exactly what is launched.
  final Uri launchUri;

  /// The host of [launchUri]: ASCII, as the browser sees it.
  final String host;

  /// The host as the book wrote it (decoded, lower case).
  final String writtenHost;

  /// The book wrote the host in other characters than the ones launched.
  bool get hostDiffers => host != writtenHost;
}

final RegExp _asciiEscape = RegExp(r'%[0-7][0-9A-Fa-f]');
final RegExp _combiningAccent = RegExp(r'[\u0300-\u036F]');
final RegExp _ipv4 = RegExp(
  r'^(?:(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}'
  r'(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$',
);

/// The address the browser will open for [address], or null when it must be
/// refused. Never throws.
ResolvedExternalLink? resolveExternalLink(String address) {
  final info = classifyExternalLink(address);
  if (!info.canOpen) return null;
  final uri = Uri.tryParse(address);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  final rawHost = uri.host;
  if (rawHost.isEmpty || _asciiEscape.hasMatch(rawHost)) return null;
  var written = rawHost.toLowerCase();
  if (written.contains('%')) {
    try {
      written = Uri.decodeComponent(written);
    } on FormatException {
      return null;
    }
  }
  if (written.endsWith('.') || _combiningAccent.hasMatch(written)) {
    return null;
  }
  final ascii = _ipv4.hasMatch(written) ? written : normalizeHostName(written);
  if (ascii == null) return null;
  final Uri launch;
  try {
    launch = uri.replace(host: ascii);
  } on Object {
    return null;
  }
  if (launch.host != ascii || launch.userInfo.isNotEmpty) return null;
  return ResolvedExternalLink(
    info: info,
    launchUri: launch,
    host: ascii,
    writtenHost: written,
  );
}
