/// Structured, stable errors for plugin package rejection.
library;

/// Every error code a plugin package check can raise.
///
/// The [code] strings are a public contract (documented to plugin authors,
/// shared with the JSON vectors and asserted by a golden test): never rename
/// one. Each constant notes the task that first raises it; parsing in this
/// library raises only `manifest.malformed`, `manifest.missing-field`,
/// `manifest.invalid-field`, `manifest.unknown-capability` and
/// `manifest.invalid-setting`.
enum PackageErrorCode {
  /// The manifest text is not valid JSON, or its top level is not an object.
  manifestMalformed(
    'manifest.malformed',
    'The plugin manifest could not be read. The plugin file is damaged or '
        'not a Golpo plugin.',
  ),

  /// The manifest bytes are not valid UTF-8 (strict reader, task 1.5).
  manifestInvalidEncoding(
    'manifest.invalid-encoding',
    'The plugin manifest is not valid text. The plugin file is damaged.',
  ),

  /// The manifest contains the same key twice (strict reader, task 1.5).
  manifestDuplicateKey(
    'manifest.duplicate-key',
    'The plugin manifest repeats an entry, so it is ambiguous and was '
        'rejected.',
  ),

  /// A required manifest field is absent.
  manifestMissingField(
    'manifest.missing-field',
    'The plugin manifest is missing a required entry.',
  ),

  /// A manifest field has the wrong type or an unacceptable value.
  manifestInvalidField(
    'manifest.invalid-field',
    'The plugin manifest has an entry that is not valid.',
  ),

  /// A capability name is not one the host knows.
  manifestUnknownCapability(
    'manifest.unknown-capability',
    'The plugin asks for an ability this version of Golpo does not offer.',
  ),

  /// A network or sign-in permission entry is not acceptable (tasks 1.3, 1.4).
  manifestInvalidPermission(
    'manifest.invalid-permission',
    'The plugin asks for network access that Golpo does not allow.',
  ),

  /// Permissions contradict the declared capabilities (task 1.3).
  manifestInconsistentPermissions(
    'manifest.inconsistent-permissions',
    "The plugin's permissions do not match the abilities it declares.",
  ),

  /// A settings entry is invalid.
  manifestInvalidSetting(
    'manifest.invalid-setting',
    'The plugin declares a setting that is not valid.',
  ),

  /// The archive has an entry other than the allowed ones (task 1.7).
  packageUnexpectedEntry(
    'package.unexpected-entry',
    'The plugin package contains files it is not allowed to contain, so it '
        'was rejected.',
  ),

  /// An archive entry path is absolute, traverses upward or is a link
  /// (task 1.7).
  packageUnsafePath(
    'package.unsafe-path',
    'The plugin package contains an unsafe file path, so it was rejected.',
  ),

  /// The package or one of its parts exceeds a size limit (tasks 1.7, 1.14).
  packageTooLarge(
    'package.too-large',
    'The plugin package is larger than Golpo allows.',
  ),

  /// The archive cannot be read as a plugin package (task 1.7).
  packageUnreadable(
    'package.unreadable',
    'The plugin package could not be opened. The file is damaged or not a '
        'Golpo plugin.',
  ),

  /// The bundle's SHA-256 differs from `bundle.sha256` (tasks 1.8, 1.15).
  packageHashMismatch(
    'package.hash-mismatch',
    "The plugin's code does not match what its manifest promises. It may "
        'have been tampered with and should not be trusted.',
  ),

  /// An unpacked manifest has no `bundle.sha256` (task 1.15).
  packageHashMissing(
    'package.hash-missing',
    'The plugin does not say what its code should look like, so it cannot '
        'be checked and was rejected.',
  ),

  /// The signature does not verify (task 1.8).
  packageBadSignature(
    'package.bad-signature',
    'This plugin could not be verified and should not be trusted. Its '
        'signature does not match, so it may have been changed after it was '
        'published.',
  ),

  /// The signature could not be fetched for a reason other than not found
  /// (task 1.19).
  packageSignatureUnavailable(
    'package.signature-unavailable',
    "The plugin's signature could not be checked right now. Try again later.",
  ),

  /// The plugin needs a newer app (task 1.6).
  packageApiTooNew(
    'package.api-too-new',
    'This plugin needs a newer version of Golpo. Update the app to use it.',
  ),

  /// The plugin targets a retired API major (task 1.6).
  packageApiUnsupported(
    'package.api-unsupported',
    "This plugin was made for an older version of Golpo's plugin system and "
        'no longer works. Ask its author for an update.',
  ),

  /// The unpacked manifest names a bundle on another host (task 1.14).
  packageBundleOtherHost(
    'package.bundle-other-host',
    'The plugin points to code on another website, which Golpo does not '
        'allow.',
  ),

  /// The unpacked manifest's bundle name is not a single file name
  /// (task 1.14).
  packageBundlePathInvalid(
    'package.bundle-path-invalid',
    'The plugin names its code file in a way Golpo does not allow.',
  ),

  /// The bundle named by the manifest is not there (task 1.14).
  packageBundleMissing(
    'package.bundle-missing',
    "The plugin's code file could not be found.",
  ),

  /// Unpacked installs are refused in App Store-safe mode (task 1.14).
  packageUnpackedDisabled(
    'package.unpacked-disabled',
    "Installing plugins from links isn't available in this version.",
  );

  const PackageErrorCode(this.code, this.userMessage);

  /// The stable string code, `<area>.<kebab-name>`.
  final String code;

  /// Plain-language explanation for the user, free of technical detail.
  final String userMessage;

  /// The code for [code], or null when unknown.
  static PackageErrorCode? fromCode(String code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// One reason a package or manifest was rejected.
class PackageError {
  const PackageError(this.code, {this.field, this.value, this.detail = ''});

  /// What went wrong.
  final PackageErrorCode code;

  /// Manifest field path (`permissions.signIn`, `settings[0].type`) or archive
  /// entry name the error is about, when there is one.
  final String? field;

  /// The offending value when it is safe and useful to name (a capability, a
  /// domain), otherwise null.
  final String? value;

  /// Technical detail for logs and authors. Never shown to users as is.
  final String detail;

  /// The stable string code.
  String get codeName => code.code;

  /// A message safe to show to users: plain language, no stack traces and no
  /// raw exception text. Names the value or field when there is one.
  String get message {
    final subject = value ?? field;
    if (subject == null) return code.userMessage;
    return '${code.userMessage} (Problem: $subject.)';
  }

  @override
  bool operator ==(Object other) =>
      other is PackageError &&
      other.code == code &&
      other.field == field &&
      other.value == value &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(code, field, value, detail);

  @override
  String toString() =>
      'PackageError($codeName${field == null ? '' : ', $field'}'
      '${detail.isEmpty ? '' : ': $detail'})';
}
