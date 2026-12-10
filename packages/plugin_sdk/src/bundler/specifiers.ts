// Which import specifiers can never work inside the Golpo sandbox.
//
// The sandbox is a bare QuickJS-ng engine with a fixed global allowlist (no Node.js, no
// module loader, no network except `host.fetch`). So the following cannot exist at run time:
//   - Node.js built-in modules, with or without the `node:` prefix, taken from the running
//     Node's `module.builtinModules` plus the `node:` prefix rule (which also covers modules
//     that exist only under it, such as `node:sqlite` or `node:test`);
//   - anything that names a URL or another runtime's scheme (`https://...`, `data:`, `npm:`,
//     `bun:`, `file:`): remote code is never fetched or trusted.
// A bare name such as `events` or `punycode` that is also an npm package name is still the
// built-in for Node's resolver; the message points at the trailing-slash form that selects the
// package. Everything else must resolve inside the project (its `node_modules` included).
import { builtinModules, isBuiltin } from 'node:module';
import { isAbsolute } from 'node:path';

/** The builtin names this Node knows, for messages and tests. */
export const NODE_BUILTINS: readonly string[] = [...builtinModules].sort();

const URL_SCHEME = /^[a-zA-Z][a-zA-Z0-9+.-]*:/;

/** Why `specifier` is banned, or undefined when it is allowed. */
export function bannedSpecifierReason(specifier: string): string | undefined {
  if (isAbsolute(specifier)) return undefined;
  if (specifier.startsWith('node:')) {
    return 'is a Node.js built-in module; the Golpo sandbox has no Node.js APIs (use the host object instead)';
  }
  if (URL_SCHEME.test(specifier)) {
    return 'names a URL or a scheme other than a package or file path; plugin code is bundled from local files only';
  }
  if (builtinModules.includes(specifier) || isBuiltin(specifier)) {
    const hint = specifier.includes('/') ? '' : `; to use the npm package of the same name, import "${specifier}/"`;
    return `is a Node.js built-in module; the Golpo sandbox has no Node.js APIs${hint}`;
  }
  return undefined;
}
