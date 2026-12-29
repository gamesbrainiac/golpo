/// Outcomes of contract validation (task 4.2): the validated value with the
/// issues found on the way, or a whole-result rejection.
library;

/// The `plugin-fault` reason contract rejections map to by default.
const invalidOutputReason = 'invalid-output';

/// The `plugin-fault` reason of a refused download descriptor (spec,
/// "Download descriptor contract").
const invalidDescriptorReason = 'invalid-descriptor';

/// The `plugin-fault` reason of a content key whose scheme is not one of the
/// host's ciphers (spec, "Content-key descriptors").
const unsupportedCipherReason = 'unsupported-cipher';

/// Machine-readable reason of an issue or rejection. [code] is the stable
/// string logged to the plugin log.
enum ContractReason {
  notAnObject('not-an-object'),
  notAList('not-a-list'),
  missingField('missing-field'),
  wrongType('wrong-type'),
  empty('empty'),
  tooLong('too-long'),
  outOfRange('out-of-range'),
  invalidId('invalid-id'),
  duplicateId('duplicate-id'),
  idMismatch('id-mismatch'),
  invalidUrl('invalid-url'),
  urlNotAllowed('url-not-allowed'),
  unknownValue('unknown-value'),
  unsupportedAvailability('unsupported-availability'),
  invalidDate('invalid-date'),
  invalidLanguage('invalid-language'),
  futureTimestamp('future-timestamp'),
  tooMany('too-many'),
  truncated('truncated'),

  /// Text that is not in the one encoding the contract names (content key
  /// and IV base64, `sha256` hex).
  invalidEncoding('invalid-encoding'),

  /// A request header the host sets itself or never sends for a plugin.
  forbiddenHeader('forbidden-header'),

  /// A field that contradicts another one (an IV in the wrong place).
  unexpectedField('unexpected-field'),

  /// A text descriptor carrying a `contentKey` (texts are never encrypted).
  contentKeyNotAllowed('content-key-not-allowed'),

  /// A text descriptor whose `format` differs from the requested one.
  formatMismatch('format-mismatch'),

  /// A field of a later host API minor than the plugin declares.
  needsNewerApi('needs-newer-api'),

  /// An item tag that repeats one of the app's own badges, or names credits.
  reservedTag('reserved-tag'),

  /// An item tag that names a price or a currency.
  priceTag('price-tag'),

  /// An item tag the item already has, ignoring case.
  duplicateTag('duplicate-tag');

  const ContractReason(this.code);

  final String code;
}

/// What happened to the data an issue is about.
enum ContractIssueKind {
  /// A whole list item was dropped.
  itemDropped('item-dropped'),

  /// One optional field (or list entry inside a field) was dropped; the
  /// rest was kept.
  fieldDropped('field-dropped'),

  /// A value was cut to its limit.
  truncated('truncated');

  const ContractIssueKind(this.code);

  final String code;
}

/// One thing the host dropped or cut, for the plugin log.
final class ContractIssue {
  const ContractIssue({
    required this.kind,
    required this.path,
    required this.reason,
    this.index,
  });

  final ContractIssueKind kind;

  /// Field path, such as `items[3].title` or `sampleUrl`. Never contains
  /// plugin-controlled text.
  final String path;

  final ContractReason reason;

  /// Index of the list item concerned, when there is one.
  final int? index;

  /// `<kind> <path> <reason>`, safe to log.
  String get message => '${kind.code} $path ${reason.code}';

  @override
  bool operator ==(Object other) =>
      other is ContractIssue &&
      other.kind == kind &&
      other.path == path &&
      other.reason == reason &&
      other.index == index;

  @override
  int get hashCode => Object.hash(kind, path, reason, index);

  @override
  String toString() => 'ContractIssue($message)';
}

/// Why a whole result was refused. It maps to `plugin-fault` with reason
/// [faultReason] (`invalid-output` unless the contract names another).
final class ContractRejection {
  const ContractRejection(
    this.reason,
    this.path, {
    this.faultReason = invalidOutputReason,
  });

  final ContractReason reason;

  /// Field path of the offending value, empty for the result itself.
  final String path;

  /// The `plugin-fault` reason: [invalidOutputReason],
  /// [invalidDescriptorReason] or [unsupportedCipherReason].
  final String faultReason;

  String get message =>
      '$faultReason ${path.isEmpty ? '' : '$path '}${reason.code}';

  @override
  bool operator ==(Object other) =>
      other is ContractRejection &&
      other.reason == reason &&
      other.path == path &&
      other.faultReason == faultReason;

  @override
  int get hashCode => Object.hash(reason, path, faultReason);

  @override
  String toString() => 'ContractRejection($message)';
}

/// The result of validating one entry point's output.
sealed class ContractResult<T> {
  const ContractResult();

  /// The validated value, or null when rejected.
  T? get valueOrNull;
}

/// The output was usable. [issues] lists what was dropped or cut (at most
/// `ContractLimits.maxReportedIssues`; [omittedIssues] counts the rest).
final class ContractAccepted<T> extends ContractResult<T> {
  const ContractAccepted(
    this.value, {
    this.issues = const [],
    this.omittedIssues = 0,
  });

  final T value;
  final List<ContractIssue> issues;
  final int omittedIssues;

  @override
  T? get valueOrNull => value;

  /// Every issue, reported or not.
  int get issueCount => issues.length + omittedIssues;
}

/// The output was refused as a whole.
final class ContractRejected<T> extends ContractResult<T> {
  const ContractRejected(this.rejection);

  final ContractRejection rejection;

  @override
  T? get valueOrNull => null;
}
