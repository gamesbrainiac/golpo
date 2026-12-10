/// URL rules for plugin output (task 4.2).
library;

import '../domain_allowlist.dart';
import '../host_name.dart';
import 'contract_limits.dart';
import 'contract_result.dart';

/// Result of [checkContractUrl]: the checked URL, or the reason it failed.
typedef UrlOutcome = ({Uri? uri, ContractReason? reason});

/// Anything URL parsers disagree about, and everything outside printable
/// ASCII: backslashes, whitespace, controls and non-ASCII text (hosts must
/// arrive as A-labels, paths percent-encoded).
final _unsafeUrlText = RegExp(r'[\\\s\x00-\x1F\x7F-￿]');

final _authority = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*://([^/?#]*)');

/// Checks [text] as a URL the app may fetch or open.
///
/// Always: at most `ContractLimits.urlMaxLength` characters, printable ASCII
/// only, no backslash or whitespace, scheme `https` (any case), an authority
/// with no userinfo (not even an empty one), the default port, a host that
/// [normalizeHostName] accepts (so no IP literal in any spelling, no
/// percent-escapes, one optional trailing dot). The fragment is dropped.
///
/// With an [allowlist] the host must also be allowed by it (the
/// `sampleUrl`, file and sign-in rule). Without one the host must be a public
/// looking name: not single-label and not under a special-use top level
/// label such as `localhost` or `local` (the cover rule: the spec asks only
/// for HTTPS there).
///
/// The returned URL carries the normalised host that was checked.
UrlOutcome checkContractUrl(String text, {DomainAllowlist? allowlist}) {
  UrlOutcome fail(ContractReason r) => (uri: null, reason: r);
  if (text.length > ContractLimits.urlMaxLength) {
    return fail(ContractReason.tooLong);
  }
  if (_unsafeUrlText.hasMatch(text)) return fail(ContractReason.invalidUrl);
  final authority = _authority.firstMatch(text);
  if (authority == null || authority[1]!.contains(RegExp(r'[@%]'))) {
    return fail(ContractReason.invalidUrl);
  }
  final Uri? parsed;
  try {
    parsed = Uri.tryParse(text);
  } on Object {
    return fail(ContractReason.invalidUrl);
  }
  if (parsed == null ||
      parsed.scheme != 'https' ||
      !parsed.hasAuthority ||
      parsed.userInfo.isNotEmpty ||
      parsed.host.isEmpty ||
      parsed.host.contains('%') ||
      (parsed.hasPort && parsed.port != 443)) {
    return fail(ContractReason.invalidUrl);
  }
  final uri = parsed.removeFragment();
  if (allowlist != null) {
    final checked = allowlist.checkedUri(uri);
    return checked == null
        ? fail(ContractReason.urlNotAllowed)
        : (uri: checked, reason: null);
  }
  final String host;
  try {
    host = Uri.decodeComponent(uri.host);
  } on FormatException {
    return fail(ContractReason.invalidUrl);
  }
  final normalized = normalizeHostName(host);
  if (normalized == null) return fail(ContractReason.invalidUrl);
  final labels = normalized.split('.');
  if (labels.length < 2 || specialUseNames.contains(labels.last)) {
    return fail(ContractReason.urlNotAllowed);
  }
  return (uri: uri.replace(host: normalized), reason: null);
}
