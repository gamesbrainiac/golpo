// The unpacked package form (REF-119): a directory holding `manifest.json`, the bundle the manifest
// names, the icon when there is one and `signature` when signed, as plain files that a repository
// or a web folder can serve. The app installs it by fetching exactly those files
// (packages/golpo_plugin_host/lib/src/install/unpacked_source.dart) and runs the same verifier as
// for an archive (unpacked_validation.dart), so this module does the same:
//
//   * `verifyDirectory` reads only the files the manifest names (plus `manifest.json` and
//     `signature`), never through a symbolic link, bounded by the limits, and applies the packed
//     form's checks in the packed form's order (verify.ts). Other files in the directory are never
//     read, as the app never fetches them; they are reported so the author knows.
//   * `writeUnpackedDirectory` writes the files into a temporary sibling directory, checks them
//     with `verifyDirectory` and renames it into place, so a failed run leaves nothing behind.
//     It writes only into a directory that does not exist or is empty: nothing is ever replaced
//     or deleted.
//
// The flat file-name rule for the bundle and icon (no separators, `..`, absolute or drive paths,
// leading dot, control characters; length bound from limits.json) is enforced where the manifest's
// file names are read (`manifestFileNames`, archive.ts), which both forms go through, with the
// app's codes `package.bundle-path-invalid` and `manifest.invalid-field`.
import { createHash, randomBytes } from 'node:crypto';
import { lstatSync, mkdirSync, readdirSync, renameSync, rmdirSync, rmSync, statSync } from 'node:fs';
import { basename, dirname, join } from 'node:path';
import { makeError, type PackageError } from '../manifest/errors.js';
import { canonicalJson } from '../sign/canonical-json.js';
import { type JsonObject, type JsonValue, parseStrictJson, StrictJsonError } from '../sign/strict-json.js';
import { ArchiveError, type PackageFiles, packageEntries } from './archive.js';
import { FileProblem, writeFileAtomic } from './files.js';
import { gatherPackageFiles } from './gather.js';
import { type FilesVerdict, verifyGatheredFiles } from './verify.js';

export type DirectoryVerdict = FilesVerdict & {
  /** Names in the directory that the package does not use (never read; the app never fetches them). */
  readonly ignored: readonly string[];
};

const failed = (...errors: PackageError[]): DirectoryVerdict => ({ ok: false, errors, ignored: [] });

/** The app's verdict on the unpacked package in `dir`. Never throws on bad input. */
export function verifyDirectory(dir: string): DirectoryVerdict {
  let files: PackageFiles;
  let names: string[];
  try {
    if (!statSync(dir).isDirectory()) return failed(makeError('package.unreadable', { detail: 'not a directory' }));
    files = gatherPackageFiles(dir);
    names = readdirSync(dir);
  } catch (e) {
    if (e instanceof ArchiveError || e instanceof FileProblem) return failed(e.error);
    if ((e as { code?: unknown }).code === 'ENOENT') return failed(makeError('package.unreadable', { detail: 'no such directory' }));
    return failed(makeError('package.unreadable', { detail: 'cannot read the directory' }));
  }
  const used = new Set(packageEntries(files).map((entry) => entry.name));
  const ignored = names.filter((name) => !used.has(name)).sort();
  return { ...verifyGatheredFiles(files), ignored };
}

const isObject = (v: JsonValue | undefined): v is JsonObject => typeof v === 'object' && v !== null && !Array.isArray(v);

const sha256Hex = (bytes: Uint8Array): string => createHash('sha256').update(bytes).digest('hex');

/**
 * Fills a missing (absent or null) `bundle.sha256` / `icon.sha256` from the files beside the
 * manifest. A declared hash is never touched: a wrong one stays wrong and fails the checks
 * (`package.hash-mismatch`), so a stale build is not papered over. The manifest is rewritten as
 * two-space JSON (what `build` writes) only when a hash was added, and the rewrite is checked to
 * read back to the same canonical form.
 */
export function fillMissingHashes(files: PackageFiles): PackageFiles {
  let manifest: JsonValue;
  try {
    manifest = parseStrictJson(files.manifest);
  } catch (e) {
    if (e instanceof StrictJsonError) return files; // reported by the checks that follow
    throw e;
  }
  if (!isObject(manifest)) return files;
  let changed = false;
  for (const [section, bytes] of [['bundle', files.bundle], ['icon', files.icon]] as const) {
    const value = manifest[section];
    if (bytes === undefined || !isObject(value)) continue;
    if (value['sha256'] === undefined || value['sha256'] === null) {
      value['sha256'] = sha256Hex(bytes);
      changed = true;
    }
  }
  if (!changed) return files;
  const rewritten = new TextEncoder().encode(`${JSON.stringify(manifest, null, 2)}\n`);
  try {
    const again = parseStrictJson(rewritten);
    const a = canonicalJson(again);
    const b = canonicalJson(manifest);
    if (a.length !== b.length || a.some((byte, i) => byte !== b[i])) return files;
  } catch {
    return files;
  }
  return { ...files, manifest: rewritten };
}

const unwritable = (detail: string): FileProblem => new FileProblem(makeError('package.unreadable', { detail }));

/**
 * Checks that `out` can receive an unpacked package: it does not exist (its parent does), or it is
 * an empty directory. Anything else is refused: this never replaces or deletes existing files.
 */
function checkOutputDirectory(out: string): void {
  let entry;
  try {
    entry = lstatSync(out);
  } catch (e) {
    if ((e as { code?: unknown }).code !== 'ENOENT') throw unwritable(`cannot use the output directory ${basename(out)}`);
    try {
      if (!statSync(dirname(out)).isDirectory()) throw new Error('not a directory');
    } catch {
      throw unwritable(`the parent of the output directory ${basename(out)} does not exist`);
    }
    return;
  }
  if (!entry.isDirectory()) throw unwritable(`${basename(out)} exists and is not a directory`);
  if (readdirSync(out).length > 0) {
    throw unwritable(`the output directory ${basename(out)} is not empty; choose a new or empty directory (nothing is replaced or deleted)`);
  }
}

/**
 * Writes `files` into the directory `out` (new or empty): to a temporary sibling first, checked
 * with `verifyDirectory`, then renamed into place. Throws FileProblem; on any failure the
 * temporary directory (which holds only files written here) is removed.
 */
export function writeUnpackedDirectory(out: string, files: PackageFiles): void {
  checkOutputDirectory(out);
  const temp = join(dirname(out), `.${basename(out)}.${randomBytes(6).toString('hex')}.tmp`);
  try {
    mkdirSync(temp, { mode: 0o755 });
  } catch {
    throw unwritable(`cannot create a temporary directory beside ${basename(out)}`);
  }
  try {
    for (const entry of packageEntries(files)) writeFileAtomic(join(temp, entry.name), entry.data);
    const check = verifyDirectory(temp);
    if (!check.ok) throw new FileProblem(check.errors[0] as PackageError);
    // An empty output directory is replaced by the rename; rmdir only ever removes an empty one.
    try {
      rmdirSync(out);
    } catch (e) {
      if ((e as { code?: unknown }).code !== 'ENOENT') throw unwritable(`cannot use the output directory ${basename(out)}`);
    }
    renameSync(temp, out);
  } catch (e) {
    rmSync(temp, { recursive: true, force: true });
    if (e instanceof FileProblem) throw e;
    throw unwritable(`cannot write the output directory ${basename(out)}`);
  }
}
