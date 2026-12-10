// A texts plugin project on disk for the texts conformance tests (TXT-403): the reference texts-only plugin
// (`test/fixtures/texts-reference/`) or a variant of its source, with its replay fixtures and sample inputs.
import { createHash } from 'node:crypto';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const TEXTS_REFERENCE_DIR = fileURLToPath(new URL('../fixtures/texts-reference/', import.meta.url));

export const textsReferenceSource = (): string => readFileSync(join(TEXTS_REFERENCE_DIR, 'plugin.js'), 'utf8');
export const textsReferenceManifest = (): Record<string, unknown> => JSON.parse(readFileSync(join(TEXTS_REFERENCE_DIR, 'manifest.json'), 'utf8')) as Record<string, unknown>;
export const textsReferenceConfig = (): Record<string, unknown> => JSON.parse(readFileSync(join(TEXTS_REFERENCE_DIR, 'conformance.json'), 'utf8')) as Record<string, unknown>;

export interface TextsProjectOptions {
  /** The bundle's source (default: the reference plugin's). */
  readonly bundle?: string;
  /** Changes the manifest before it is written. */
  readonly manifest?: (manifest: Record<string, unknown>) => void;
  /** Changes `conformance.json` before it is written (default: the reference sample inputs). */
  readonly config?: (config: Record<string, unknown>) => void;
  /** Extra files, by path (`fixtures/more.json`). */
  readonly files?: Readonly<Record<string, string>>;
}

/** Edits the reference source: `edit(source)`, and fails loudly when the text to replace is not there. */
export function editSource(from: string, to: string, source: string = textsReferenceSource()): string {
  if (!source.includes(from)) throw new Error(`the reference plugin has no text ${JSON.stringify(from)} to replace`);
  return source.replace(from, to);
}

/** Writes a texts plugin project to a new temporary directory and returns it. */
export function writeTextsProject(options: TextsProjectOptions = {}): string {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-texts-'));
  const bundle = options.bundle ?? textsReferenceSource();
  const manifest = textsReferenceManifest();
  options.manifest?.(manifest);
  manifest['bundle'] = { file: 'plugin.js', sha256: createHash('sha256').update(bundle).digest('hex') };
  writeFileSync(join(dir, 'plugin.js'), bundle);
  writeFileSync(join(dir, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`);
  cpSync(join(TEXTS_REFERENCE_DIR, 'fixtures'), join(dir, 'fixtures'), { recursive: true });
  const config = textsReferenceConfig();
  options.config?.(config);
  writeFileSync(join(dir, 'conformance.json'), `${JSON.stringify(config, null, 2)}\n`);
  for (const [path, text] of Object.entries(options.files ?? {})) {
    mkdirSync(join(dir, path, '..'), { recursive: true });
    writeFileSync(join(dir, path), text);
  }
  return dir;
}
