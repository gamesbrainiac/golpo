// A plugin project on disk for the conformance tests: the runtime's well-behaved fixture plugin (the Dart
// conformance fixture, `packages/golpo_plugin_host/test/fixtures/conformance/`) or a variant of its source, with
// the replay fixtures and sample inputs of `tools/plugin-fixtures/conformance/`.
import { createHash } from 'node:crypto';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const FIXTURE_PLUGIN_DIR = fileURLToPath(new URL('../../../golpo_plugin_host/test/fixtures/conformance/', import.meta.url));
export const CONFORMANCE_INPUTS_DIR = fileURLToPath(new URL('../../../../tools/plugin-fixtures/conformance/', import.meta.url));

export const fixturePluginSource = (): string => readFileSync(join(FIXTURE_PLUGIN_DIR, 'plugin.js'), 'utf8');
export const fixtureManifest = (): Record<string, unknown> => JSON.parse(readFileSync(join(FIXTURE_PLUGIN_DIR, 'manifest.json'), 'utf8')) as Record<string, unknown>;

export interface ProjectOptions {
  /** The bundle's source (default: the fixture plugin's). */
  readonly bundle?: string;
  /** Changes the manifest before it is written. */
  readonly manifest?: (manifest: Record<string, unknown>) => void;
  /** Copy the replay fixtures and `conformance.json` of the fixture plugin (default true). */
  readonly inputs?: boolean;
  /** Extra files, by path. */
  readonly files?: Readonly<Record<string, string>>;
}

/** Writes a plugin project to a new temporary directory and returns it. */
export function writeProject(options: ProjectOptions = {}): string {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-conformance-'));
  const bundle = options.bundle ?? fixturePluginSource();
  const manifest = fixtureManifest();
  options.manifest?.(manifest);
  manifest['bundle'] = { file: 'plugin.js', sha256: createHash('sha256').update(bundle).digest('hex') };
  writeFileSync(join(dir, 'plugin.js'), bundle);
  writeFileSync(join(dir, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`);
  if (options.inputs !== false) {
    cpSync(join(CONFORMANCE_INPUTS_DIR, 'fixtures'), join(dir, 'fixtures'), { recursive: true });
    cpSync(join(CONFORMANCE_INPUTS_DIR, 'conformance.json'), join(dir, 'conformance.json'));
  }
  for (const [path, text] of Object.entries(options.files ?? {})) {
    mkdirSync(join(dir, path, '..'), { recursive: true });
    writeFileSync(join(dir, path), text);
  }
  return dir;
}
