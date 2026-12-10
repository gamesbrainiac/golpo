// Plugin and API versions, ported from
// packages/golpo_core/lib/src/plugins/versions.dart and api_compatibility.dart.
//
// Numeric parts are `bigint`s limited to what a 64-bit signed integer holds,
// because the app parses them with Dart's `int.tryParse` and rejects a version
// whose number overflows; a JavaScript `number` would silently round.
import { makeError, type PackageError } from './errors.js';

const INT64_MAX = 9223372036854775807n;

export interface SemanticVersion {
  readonly major: bigint;
  readonly minor: bigint;
  readonly patch: bigint;
  readonly preRelease: readonly string[];
  readonly build: string;
}

export interface ApiVersion {
  readonly major: bigint;
  readonly minor: bigint;
}

const SEMVER =
  /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?(?:\+([0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*))?$/;

const API_VERSION = /^(0|[1-9]\d*)\.(0|[1-9]\d*)$/;

function int64(digits: string): bigint | undefined {
  const value = BigInt(digits);
  return value > INT64_MAX ? undefined : value;
}

/** Parses a semantic version (semver.org 2.0.0); undefined when it is not one or a number overflows 64 bits. */
export function parseSemanticVersion(text: string): SemanticVersion | undefined {
  const m = SEMVER.exec(text);
  if (m === null) return undefined;
  const major = int64(m[1] as string);
  const minor = int64(m[2] as string);
  const patch = int64(m[3] as string);
  if (major === undefined || minor === undefined || patch === undefined) return undefined;
  return { major, minor, patch, preRelease: m[4] === undefined ? [] : m[4].split('.'), build: m[5] ?? '' };
}

/** Parses `major.minor`; undefined when it is not that or a number overflows 64 bits. */
export function parseApiVersion(text: string): ApiVersion | undefined {
  const m = API_VERSION.exec(text);
  if (m === null) return undefined;
  const major = int64(m[1] as string);
  const minor = int64(m[2] as string);
  return major === undefined || minor === undefined ? undefined : { major, minor };
}

export function formatApiVersion(v: ApiVersion): string {
  return `${v.major}.${v.minor}`;
}

/** The API version the SDK targets (the host API this SDK's types describe). */
export const HOST_API: ApiVersion = { major: 1n, minor: 0n };

export type ApiCompatibility = { readonly ok: true } | { readonly ok: false; readonly error: PackageError };

/**
 * Whether a plugin declaring `declared` runs on a host supporting `host`
 * (default: the app's host API 1.0): same major and a minor no greater than
 * the host's. A lower major is `package.api-unsupported`, a higher major or
 * minor `package.api-too-new`. Numbers compare numerically (`1.10` > `1.9`).
 */
export function checkApiCompatibility(declared: ApiVersion, host: ApiVersion = HOST_API): ApiCompatibility {
  const declaredText = `plugin declares API ${formatApiVersion(declared)}`;
  const hostText = `host supports API ${formatApiVersion(host)}`;
  if (declared.major < host.major) {
    return {
      ok: false,
      error: makeError('package.api-unsupported', { detail: `${declaredText}, a retired major; ${hostText}` }),
    };
  }
  if (declared.major > host.major || (declared.major === host.major && declared.minor > host.minor)) {
    return {
      ok: false,
      error: makeError('package.api-too-new', { detail: `${declaredText}, which is newer; ${hostText}` }),
    };
  }
  return { ok: true };
}
