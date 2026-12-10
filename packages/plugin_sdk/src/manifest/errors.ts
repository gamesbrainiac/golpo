// The error vocabulary of the app's package validation, ported from
// packages/golpo_core/lib/src/plugins/package_error.dart.
//
// The code strings are a public contract shared with the Dart host and the
// vectors: never rename one. `userMessage` is the plain-language text the app
// shows; `detail` is technical text for authors. Neither is part of the
// verdict (the vectors compare codes and fields only).

/** Every code a plugin package check can raise, with the app's user message. */
export const ERROR_CODES = {
  'manifest.malformed':
    'The plugin manifest could not be read. The plugin file is damaged or not a Golpo plugin.',
  'manifest.invalid-encoding': 'The plugin manifest is not valid text. The plugin file is damaged.',
  'manifest.duplicate-key': 'The plugin manifest repeats an entry, so it is ambiguous and was rejected.',
  'manifest.missing-field': 'The plugin manifest is missing a required entry.',
  'manifest.invalid-field': 'The plugin manifest has an entry that is not valid.',
  'manifest.unknown-capability': 'The plugin asks for an ability this version of Golpo does not offer.',
  'manifest.invalid-permission': 'The plugin asks for network access that Golpo does not allow.',
  'manifest.inconsistent-permissions': "The plugin's permissions do not match the abilities it declares.",
  'manifest.invalid-setting': 'The plugin declares a setting that is not valid.',
  'package.unexpected-entry':
    'The plugin package contains files it is not allowed to contain, so it was rejected.',
  'package.unsafe-path': 'The plugin package contains an unsafe file path, so it was rejected.',
  'package.too-large': 'The plugin package is larger than Golpo allows.',
  'package.unreadable':
    'The plugin package could not be opened. The file is damaged or not a Golpo plugin.',
  'package.hash-mismatch':
    "The plugin's code does not match what its manifest promises. It may have been tampered with and should not be trusted.",
  'package.hash-missing':
    'The plugin does not say what its code should look like, so it cannot be checked and was rejected.',
  'package.bad-signature':
    'This plugin could not be verified and should not be trusted. Its signature does not match, so it may have been changed after it was published.',
  'package.signature-unavailable':
    "The plugin's signature could not be checked right now. Try again later.",
  'package.api-too-new': 'This plugin needs a newer version of Golpo. Update the app to use it.',
  'package.api-unsupported':
    "This plugin was made for an older version of Golpo's plugin system and no longer works. Ask its author for an update.",
  'package.bundle-other-host': 'The plugin points to code on another website, which Golpo does not allow.',
  'package.bundle-path-invalid': 'The plugin names its code file in a way Golpo does not allow.',
  'package.bundle-missing': "The plugin's code file could not be found.",
  'package.unpacked-disabled': "Installing plugins from links isn't available in this version.",
} as const;

export type PackageErrorCode = keyof typeof ERROR_CODES;

/** One reason a manifest or package was rejected (the app's `PackageError`). */
export interface PackageError {
  readonly code: PackageErrorCode;
  /** Manifest field path (`permissions.signIn`, `settings[0].type`), when there is one. */
  readonly field?: string;
  /** The offending value when it is safe and useful to name. */
  readonly value?: string;
  /** Technical detail for authors. */
  readonly detail: string;
  /** For `manifest.invalid-permission`: the allowlist's diagnosis (`ip-literal`, `too-many`, ...). */
  readonly problem?: string;
  /** The app's user-facing text: plain language naming the value or field. */
  readonly message: string;
}

export interface ErrorInit {
  field?: string | undefined;
  value?: string | undefined;
  detail?: string | undefined;
  problem?: string | undefined;
}

/** Builds an error in the app's message shape: the user message, then `(Problem: <value or field>.)`. */
export function makeError(code: PackageErrorCode, init: ErrorInit = {}): PackageError {
  const subject = init.value ?? init.field;
  const base = ERROR_CODES[code];
  return {
    code,
    ...(init.field === undefined ? {} : { field: init.field }),
    ...(init.value === undefined ? {} : { value: init.value }),
    detail: init.detail ?? '',
    ...(init.problem === undefined ? {} : { problem: init.problem }),
    message: subject === undefined ? base : `${base} (Problem: ${subject}.)`,
  };
}

/** Clips to 60 Unicode code points, as the app does for values it names. */
export function clip(text: string): string {
  const points = Array.from(text);
  return points.length <= 60 ? text : `${points.slice(0, 60).join('')}...`;
}

/** The length in Unicode code points (Dart `runes.length`); a lone surrogate counts as one. */
export function codePointLength(text: string): number {
  return Array.from(text).length;
}
