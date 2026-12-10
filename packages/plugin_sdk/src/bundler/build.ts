// `golpo-plugin build` (REF-107): checks the manifest, bundles the plugin (bundle.ts), runs
// the size limit, then writes the bundle and the manifest's `bundle.file` and `bundle.sha256`.
//
// All or nothing: every check runs before any file is touched, so a failed build changes
// nothing. The two writes then go through temp files in the same directory and renames, and
// the first rename is undone if the second fails.
//
// The manifest is rewritten only when `bundle.file` or `bundle.sha256` actually changes, as
// two-space JSON with a trailing newline (the form `golpo-plugin sign` writes), with every
// member and its order kept. A manifest that is already current is never touched.
//
// Signatures: a changed bundle hash changes the manifest, which makes an existing `signature`
// file wrong. The build does not delete or rewrite a signature (that needs the key); it
// leaves the file and prints a warning telling the author to run `golpo-plugin sign` again.
import { createHash } from 'node:crypto';
import {
  existsSync,
  lstatSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  unlinkSync,
  writeFileSync,
} from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { checkManifestFile, MANIFEST_FILE } from '../commands/validate.js';
import type { PackageError } from '../manifest/errors.js';
import { getLimits } from '../policy/limits.js';
import { type JsonObject, type JsonValue, parseStrictJson } from '../sign/strict-json.js';
import { type BuildProblem, bundlePlugin, displayPath, sortProblems } from './bundle.js';

/** Where the entry module is looked for when `--entry` is not given, relative to the project. */
export const ENTRY_CANDIDATES: readonly string[] = [
  'src/index.ts',
  'src/index.mts',
  'src/index.js',
  'src/index.mjs',
  'index.ts',
  'index.js',
];

export const SIGNATURE_FILE = 'signature';

export interface BuildOptions {
  /** A plugin directory or a manifest file. */
  readonly target: string;
  /** Entry module (absolute); default: the first of ENTRY_CANDIDATES in the project. */
  readonly entry?: string;
  /** File name of the bundle beside the manifest; default: the manifest's `bundle.file`. */
  readonly outFile?: string;
}

export interface BuildSuccess {
  readonly ok: true;
  readonly manifestPath: string;
  readonly bundlePath: string;
  readonly bundleFile: string;
  readonly bytes: number;
  readonly sha256: string;
  readonly bundleChanged: boolean;
  readonly manifestChanged: boolean;
  readonly warnings: readonly string[];
}

export interface BuildFailure {
  readonly ok: false;
  readonly problems: readonly BuildProblem[];
  readonly warnings: readonly string[];
}

export type BuildResult = BuildSuccess | BuildFailure;

/** `5242880` as `5 MB`, `5242881` as `5.00 MB`, `1565` as `1.5 KB`: for messages. */
export function humanSize(bytes: number): string {
  const mb = bytes / (1024 * 1024);
  if (Number.isInteger(mb) && mb > 0) return `${mb} MB`;
  return mb >= 1 ? `${mb.toFixed(2)} MB` : `${(bytes / 1024).toFixed(1)} KB`;
}

function fromPackageError(error: PackageError): BuildProblem {
  const where = error.field === undefined ? '' : `${error.field}: `;
  return { code: error.code, file: MANIFEST_FILE, message: `${where}${error.detail === '' ? error.message : error.detail}` };
}

const isObject = (value: JsonValue | undefined): value is JsonObject =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/** A plain file name in the manifest's directory (the form `sign` and the app accept). */
function isPlainFileName(name: string): boolean {
  return name !== '' && name !== '.' && name !== '..' && !/[/\\\0]/.test(name) && !name.includes(':');
}

/** Writes all `files` or none: temp files first, then renames, undone on failure. */
function commitFiles(files: readonly { readonly path: string; readonly bytes: Uint8Array }[]): void {
  const temps: string[] = [];
  const renamed: { path: string; previous: Buffer | undefined }[] = [];
  try {
    for (const [index, file] of files.entries()) {
      const temp = join(dirname(file.path), `.${basename(file.path)}.${process.pid}.${index}.tmp`);
      const mode = existsSync(file.path) ? statSync(file.path).mode & 0o777 : 0o644;
      writeFileSync(temp, file.bytes, { flag: 'wx', mode });
      temps.push(temp);
    }
    for (const [index, file] of files.entries()) {
      const previous = existsSync(file.path) ? readFileSync(file.path) : undefined;
      renameSync(temps[index] as string, file.path);
      renamed.push({ path: file.path, previous });
    }
  } catch (error) {
    for (const { path, previous } of renamed.reverse()) {
      if (previous === undefined) unlinkSync(path);
      else writeFileSync(path, previous);
    }
    throw error;
  } finally {
    for (const temp of temps) rmSync(temp, { force: true });
  }
}

/** Builds the plugin and updates its manifest. Never throws for problems with the plugin itself. */
export async function buildPlugin(options: BuildOptions, cwd: string = process.cwd()): Promise<BuildResult> {
  const fail = (problems: readonly BuildProblem[], warnings: readonly string[] = []): BuildFailure => ({
    ok: false,
    problems: sortProblems(problems),
    warnings,
  });

  // 1. The manifest must be valid, except for the hash this command is about to write.
  const report = checkManifestFile(options.target, cwd);
  const blocking = report.errors.filter((e) => e.field !== 'bundle.sha256');
  if (blocking.length > 0) return fail(blocking.map(fromPackageError));
  const manifestPath = report.file;
  const projectDir = realpathSync(dirname(manifestPath));
  let manifest: JsonValue;
  try {
    manifest = parseStrictJson(readFileSync(manifestPath));
  } catch (error) {
    return fail([{ code: 'package.unreadable', file: MANIFEST_FILE, message: `cannot read the manifest: ${(error as Error).message}` }]);
  }
  if (!isObject(manifest) || !isObject(manifest['bundle'])) {
    return fail([{ code: 'manifest.missing-field', file: MANIFEST_FILE, message: 'bundle: the manifest has no bundle section' }]);
  }
  const bundleSection = manifest['bundle'];

  // 2. The bundle's file name: a plain name beside the manifest, never one of the package's other files.
  const declared = bundleSection['file'];
  const bundleFile = options.outFile ?? (typeof declared === 'string' ? declared : '');
  const icon = manifest['icon'];
  const reserved = new Set([MANIFEST_FILE, SIGNATURE_FILE, ...(isObject(icon) && typeof icon['file'] === 'string' ? [icon['file']] : [])]);
  if (!isPlainFileName(bundleFile) || reserved.has(bundleFile)) {
    return fail([
      {
        code: 'package.bundle-path-invalid',
        file: MANIFEST_FILE,
        message: `bundle.file ${JSON.stringify(bundleFile)} must be a plain file name beside the manifest, and not ${[...reserved].join(', ')}`,
      },
    ]);
  }
  const bundlePath = join(projectDir, bundleFile);
  const manifestFile = join(projectDir, basename(manifestPath));

  // 3. The entry module.
  let entry: string;
  if (options.entry === undefined) {
    const found = ENTRY_CANDIDATES.map((c) => join(projectDir, c)).find((c) => existsSync(c) && statSync(c).isFile());
    if (found === undefined) {
      return fail([
        {
          code: 'build.no-entry',
          message: `no entry file found; looked for ${ENTRY_CANDIDATES.join(', ')} in the project (use --entry <file>)`,
        },
      ]);
    }
    entry = found;
  } else {
    entry = resolve(cwd, options.entry);
    if (!existsSync(entry) || !statSync(entry).isFile()) {
      return fail([{ code: 'build.no-entry', message: `the entry file ${JSON.stringify(options.entry)} does not exist` }]);
    }
  }

  // 4. Bundle, with the sandbox checks.
  const bundled = await bundlePlugin({ projectDir, entry });
  const problems: BuildProblem[] = [...bundled.problems];
  for (const target of [bundlePath, manifestFile]) {
    if (existsSync(target) && lstatSync(target).isSymbolicLink()) {
      problems.push({ code: 'build.output-not-regular', file: displayPath(projectDir, target), message: 'is a symbolic link; the build will not write through it' });
    }
  }
  if (existsSync(bundlePath) && bundled.inputs.includes(realpathSync(bundlePath))) {
    problems.push({
      code: 'build.output-is-source',
      file: bundleFile,
      message: 'the bundle file is also a source file of the plugin; building would overwrite it (change bundle.file)',
    });
  }

  // 5. The size limit, from the app's policy (policy/limits.json).
  const code = bundled.code;
  const bytes = code === undefined ? undefined : Buffer.from(code, 'utf8');
  const limit = getLimits().package.maxPackageBytes;
  if (bytes !== undefined && bytes.length > limit) {
    problems.push({
      code: 'package.too-large',
      file: bundleFile,
      message: `the bundle is ${bytes.length} bytes (${humanSize(bytes.length)}), over the limit of ${limit} bytes (${humanSize(limit)})`,
    });
  }
  if (problems.length > 0 || bytes === undefined) return fail(problems, bundled.warnings);

  // 6. Write.
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  const bundleChanged = !existsSync(bundlePath) || !readFileSync(bundlePath).equals(bytes);
  const manifestChanged = bundleSection['file'] !== bundleFile || bundleSection['sha256'] !== sha256;
  const warnings = [...bundled.warnings];
  const writes: { path: string; bytes: Uint8Array }[] = [];
  if (bundleChanged) writes.push({ path: bundlePath, bytes });
  if (manifestChanged) {
    bundleSection['file'] = bundleFile;
    bundleSection['sha256'] = sha256;
    writes.push({ path: manifestFile, bytes: new TextEncoder().encode(`${JSON.stringify(manifest, null, 2)}\n`) });
    if (existsSync(join(projectDir, SIGNATURE_FILE))) {
      warnings.push(
        `bundle.sha256 changed, so the existing ${SIGNATURE_FILE} file no longer matches the manifest; run "golpo-plugin sign" again`,
      );
    }
  }
  try {
    commitFiles(writes);
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    return fail([{ code: 'package.unreadable', message: `cannot write the build output${code === undefined ? '' : ` (${code})`}; nothing was changed` }], warnings);
  }
  return { ok: true, manifestPath: manifestFile, bundlePath, bundleFile, bytes: bytes.length, sha256, bundleChanged, manifestChanged, warnings };
}
