// The run-time half of `definePlugin` (task REF-104; the types are `types/entry-points.d.ts`, which
// describes this function to authors).
//
// This module is part of every plugin bundle: `golpo-plugin build` substitutes it for the specifier
// `@golpoaudio/plugin-sdk` (and `@golpoaudio/plugin-sdk/plugin`), so it must stay small and use nothing but the
// JavaScript the sandbox has: no `node:` import, no `process`, no `Buffer`, and no import of another
// module of the SDK. Everything Node-side that relates to a declaration (comparing it with the
// manifest) is in `check-declaration.ts`.

/** The entry points each capability requires: host-api-v1.md section 2 (the drift test compares). */
export const CAPABILITY_ENTRY_POINTS: Readonly<Record<string, readonly string[]>> = Object.freeze({
  search: Object.freeze(['search', 'getDetails']),
  source: Object.freeze(['getDownload']),
  account: Object.freeze(['signIn', 'signOut', 'getAccount', 'acquire']),
  metadata: Object.freeze(['lookupMetadata']),
  'progress-sync': Object.freeze(['pushProgress', 'pullProgress']),
  texts: Object.freeze(['searchTexts', 'getTextDownload']),
});

/** The property (a symbol, so the bundler's `Object.keys` does not see it) that carries the declaration of a defined plugin. */
export const DECLARATION_KEY: symbol = Symbol.for('golpo.plugin.declaration');

/** The declaration as `definePlugin` received it. */
export interface RuntimeDeclaration {
  readonly apiVersion: string;
  readonly capabilities: readonly string[];
  readonly permissions?: {
    readonly network?: readonly string[];
    readonly secureStorage?: boolean;
    readonly signIn?: readonly string[];
  };
}

const API_VERSION = /^(0|[1-9]\d*)\.(0|[1-9]\d*)$/;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const fail = (message: string): never => {
  throw new TypeError(`definePlugin: ${message}`);
};

const isStringList = (value: unknown): value is readonly string[] =>
  Array.isArray(value) && value.every((item) => typeof item === 'string');

/**
 * Checks the declaration and that every entry point the declared capabilities require is a function; returns
 * `entries` itself (the bundler looks up each member of `export default definePlugin(...)` as an entry
 * point). The declaration is kept on it under `DECLARATION_KEY`, not enumerable.
 */
export function definePlugin<E extends object>(declaration: RuntimeDeclaration, entries: E): E {
  if (!isRecord(declaration)) {
    return fail('the first argument must be the declaration object ({ apiVersion, capabilities, permissions })');
  }
  if (typeof declaration.apiVersion !== 'string' || !API_VERSION.test(declaration.apiVersion)) {
    fail(`apiVersion must be a string like "1.0", got ${JSON.stringify(declaration.apiVersion)}`);
  }
  const capabilities: unknown = declaration.capabilities;
  if (!isStringList(capabilities)) {
    return fail('capabilities must be a list of capability names');
  }
  const seen = new Set<string>();
  for (const capability of capabilities) {
    if (!Object.prototype.hasOwnProperty.call(CAPABILITY_ENTRY_POINTS, capability)) {
      fail(`unknown capability ${JSON.stringify(capability)}; the capabilities are ${Object.keys(CAPABILITY_ENTRY_POINTS).join(', ')}`);
    }
    if (seen.has(capability)) {
      fail(`capability ${JSON.stringify(capability)} is declared twice`);
    }
    seen.add(capability);
  }
  const permissions: unknown = declaration.permissions;
  if (permissions !== undefined && !isRecord(permissions)) {
    return fail('permissions must be an object');
  }
  const signIn = permissions === undefined ? undefined : permissions['signIn'];
  if (seen.has('account')) {
    if (!isStringList(signIn) || signIn.length === 0) {
      fail('the account capability needs permissions.signIn: a non-empty list of sign-in hosts');
    }
  } else if (signIn !== undefined && signIn !== null) {
    fail('permissions.signIn needs the account capability');
  }
  if (!isRecord(entries)) {
    return fail('the second argument must be an object with the entry points');
  }

  const missing: string[] = [];
  for (const capability of capabilities) {
    for (const name of CAPABILITY_ENTRY_POINTS[capability] ?? []) {
      if (typeof entries[name] !== 'function') {
        missing.push(`${name} (${capability})`);
      }
    }
  }
  if (missing.length > 0) {
    fail(`missing entry points: ${missing.join(', ')}; each must be an exported async function`);
  }

  if (Object.isExtensible(entries)) {
    Object.defineProperty(entries, DECLARATION_KEY, { value: declaration, enumerable: false, configurable: true, writable: false });
  }
  return entries;
}
