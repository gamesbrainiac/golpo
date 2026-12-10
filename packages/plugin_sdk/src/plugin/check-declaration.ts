// Compares what a plugin passes to `definePlugin` with its manifest (task REF-104).
//
// The types of `definePlugin` follow the declaration in the source, so a declaration that differs from the
// manifest would type-check one plugin and ship another. The check is pure: it takes the declaration and the
// parsed manifest and names every difference. Its caller needs the declaration of the built bundle, which
// `golpo-plugin build` cannot read without running the plugin (it never does); the harness-based
// `golpo-plugin test` loads the bundle and can read `DECLARATION_KEY` off the default export. Until a command
// does, this function is exported and tested, and is the seam: one call.
import type { RuntimeDeclaration } from './define-plugin.js';

/** One difference between the declaration and the manifest. */
export interface DeclarationProblem {
  /** The manifest field, for example `capabilities` or `permissions.signIn`. */
  readonly field: string;
  readonly message: string;
}

const asRecord = (value: unknown): Record<string, unknown> | undefined =>
  typeof value === 'object' && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : undefined;

const stringList = (value: unknown): readonly string[] =>
  Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];

const sameSet = (a: readonly string[], b: readonly string[]): boolean => {
  const left = new Set(a);
  const right = new Set(b);
  return left.size === right.size && [...left].every((item) => right.has(item));
};

const show = (items: readonly string[]): string => `[${[...items].sort().join(', ')}]`;

/**
 * The differences between `declaration` (what `definePlugin` was given) and `manifest` (the parsed
 * `manifest.json`) in the parts the types depend on: `apiVersion`, `capabilities`, `permissions.network`,
 * `permissions.secureStorage` and `permissions.signIn`. Empty when they agree.
 */
export function checkDeclaration(declaration: RuntimeDeclaration, manifest: unknown): DeclarationProblem[] {
  const problems: DeclarationProblem[] = [];
  const m = asRecord(manifest) ?? {};
  const permissions = asRecord(m['permissions']) ?? {};
  const declared = declaration.permissions ?? {};

  if (declaration.apiVersion !== m['apiVersion']) {
    problems.push({
      field: 'apiVersion',
      message: `definePlugin declares ${JSON.stringify(declaration.apiVersion)} but the manifest says ${JSON.stringify(m['apiVersion'])}`,
    });
  }
  const capabilities = stringList(m['capabilities']);
  if (!sameSet(declaration.capabilities, capabilities)) {
    problems.push({
      field: 'capabilities',
      message: `definePlugin declares ${show(declaration.capabilities)} but the manifest says ${show(capabilities)}`,
    });
  }
  const network = stringList(permissions['network']);
  if (!sameSet(declared.network ?? [], network)) {
    problems.push({
      field: 'permissions.network',
      message: `definePlugin declares ${show(declared.network ?? [])} but the manifest says ${show(network)}`,
    });
  }
  const secureStorage = permissions['secureStorage'] === true;
  if ((declared.secureStorage === true) !== secureStorage) {
    problems.push({
      field: 'permissions.secureStorage',
      message: `definePlugin declares ${declared.secureStorage === true} but the manifest says ${secureStorage}`,
    });
  }
  const signIn = stringList(permissions['signIn']);
  if (!sameSet(declared.signIn ?? [], signIn)) {
    problems.push({
      field: 'permissions.signIn',
      message: `definePlugin declares ${show(declared.signIn ?? [])} but the manifest says ${show(signIn)}`,
    });
  }
  return problems;
}
