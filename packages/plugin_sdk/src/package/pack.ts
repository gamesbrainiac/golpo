// `pack`: a plugin directory into a `.golpo` archive (REF-109).
//
// Only the files the layout names are read and written: `manifest.json`, the bundle and the icon
// the manifest names, and `signature` when there is one. Nothing else in the directory is looked
// at (no dotfiles, no key files, no sources), and a symbolic link in place of any of them is
// refused. Before anything is written the files get the app's own checks (the file names, the
// content checks, manifest validation, hash declarations, the signature, the bundle and icon
// hashes: verify.ts), so a package that the app would reject is never produced; the finished
// archive is read back with the app's reader and verifier as a last check. The archive is written
// to a temporary file and renamed, so a failure leaves nothing behind.
//
// Signatures: a `signature` that does not verify (stale after a rebuild or a manifest edit, wrong
// key, malformed) is an error, never packed. A plugin without a signature is packed as an unsigned
// package (the app installs it as unverified); `sign` can sign the archive afterwards.
import { statSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { makeError, type PackageError } from '../manifest/errors.js';
import type { PluginManifest } from '../manifest/parse.js';
import { getLimits } from '../policy/limits.js';
import { ArchiveError, checkEntryContent, manifestFileNames, MANIFEST_ENTRY, type PackageFiles, packageEntries, SIGNATURE_ENTRY, writeArchive } from './archive.js';
import { FileProblem, readRegularFile, writeFileAtomic } from './files.js';
import { type PackageTrust, type VerifiedFiles, verifyArchiveBytes, verifyGatheredFiles } from './verify.js';

export interface PackOptions {
  /** The plugin directory, or its `manifest.json`. */
  readonly target: string;
  /** The archive to write (must end in `.golpo`); default `<id>-<version>.golpo` in the plugin directory. */
  readonly out?: string;
  /** Directory relative paths resolve against. */
  readonly cwd: string;
}

export type PackResult =
  | {
      readonly ok: true;
      readonly outPath: string;
      readonly bytes: number;
      readonly bundleSha256: string;
      readonly files: readonly { readonly name: string; readonly bytes: number }[];
      readonly verified: VerifiedFiles;
      readonly trust: PackageTrust;
    }
  | { readonly ok: false; readonly errors: readonly PackageError[] };

const fail = (...errors: PackageError[]): PackResult => ({ ok: false, errors });

/** Reads the files of the plugin directory the layout names. Throws ArchiveError or FileProblem. */
function gather(dir: string): PackageFiles {
  const limits = getLimits();
  const manifest = readRegularFile(join(dir, MANIFEST_ENTRY), limits.manifest.maxManifestBytes, MANIFEST_ENTRY);
  if (manifest === undefined) {
    throw new FileProblem(makeError('package.unreadable', { field: MANIFEST_ENTRY, detail: `no ${MANIFEST_ENTRY} in the plugin directory` }));
  }
  const names = manifestFileNames(manifest);
  const bundle = readRegularFile(join(dir, names.bundle), limits.package.maxPackageBytes, names.bundle);
  if (bundle === undefined) {
    throw new FileProblem(
      makeError('package.bundle-missing', { field: names.bundle, detail: 'the bundle named by the manifest is not beside it (run golpo-plugin build)' }),
    );
  }
  let icon: Buffer | undefined;
  if (names.icon !== undefined) {
    icon = readRegularFile(join(dir, names.icon), limits.icon.maxIconBytes, names.icon);
    if (icon === undefined) {
      throw new FileProblem(
        makeError('manifest.invalid-field', { field: 'icon.file', value: names.icon, detail: 'the icon named by the manifest is not beside it' }),
      );
    }
  }
  const signature = readRegularFile(join(dir, SIGNATURE_ENTRY), limits.package.maxSignatureBytes, SIGNATURE_ENTRY);
  const files: PackageFiles = {
    manifest,
    bundleName: names.bundle,
    bundle,
    ...(names.icon === undefined || icon === undefined ? {} : { iconName: names.icon, icon }),
    ...(signature === undefined ? {} : { signature }),
  };
  const total = manifest.length + bundle.length + (icon?.length ?? 0) + (signature?.length ?? 0);
  if (total > limits.package.maxPackageBytes) {
    throw new FileProblem(
      makeError('package.too-large', { detail: `the files total ${total} bytes uncompressed, limit is ${limits.package.maxPackageBytes}` }),
    );
  }
  checkEntryContent(MANIFEST_ENTRY, manifest, 'manifest');
  checkEntryContent(names.bundle, bundle, 'bundle');
  if (icon !== undefined && names.icon !== undefined) checkEntryContent(names.icon, icon, 'icon');
  if (signature !== undefined) checkEntryContent(SIGNATURE_ENTRY, signature, 'signature');
  return files;
}

export function pack(options: PackOptions): PackResult {
  const target = resolve(options.cwd, options.target);
  let dir = target;
  try {
    if (!statSync(target).isDirectory()) dir = dirname(target);
    if (dir !== target && basename(target) !== MANIFEST_ENTRY) {
      return fail(makeError('package.unreadable', { detail: `${options.target} is not a plugin directory or a ${MANIFEST_ENTRY}` }));
    }
  } catch {
    return fail(makeError('package.unreadable', { detail: `no such plugin directory or manifest: ${options.target}` }));
  }

  let files: PackageFiles;
  try {
    files = gather(dir);
  } catch (e) {
    if (e instanceof ArchiveError || e instanceof FileProblem) return fail(e.error);
    throw e;
  }
  const verdict = verifyGatheredFiles(files);
  if (!verdict.ok) return fail(...verdict.errors);

  const outName = options.out === undefined ? `${verdict.manifest.id}-${versionText(verdict.manifest.version)}.golpo` : undefined;
  const outPath = resolve(options.cwd, options.out ?? join(dir, outName as string));
  if (!outPath.endsWith('.golpo')) {
    return fail(makeError('package.unreadable', { detail: 'the output file name must end in .golpo' }));
  }

  const archive = writeArchive(packageEntries(files));
  const limit = getLimits().package.maxArchiveBytes;
  if (archive.length > limit) {
    return fail(makeError('package.too-large', { detail: `the archive is ${archive.length} bytes, limit is ${limit}` }));
  }
  // The last check: the app's reader and verifier on exactly the bytes about to be written.
  const check = verifyArchiveBytes(archive);
  if (!check.ok) return fail(...check.errors);

  try {
    writeFileAtomic(outPath, archive);
  } catch (e) {
    if (e instanceof FileProblem) return fail(e.error);
    throw e;
  }
  return {
    ok: true,
    outPath,
    bytes: archive.length,
    bundleSha256: verdict.bundle.sha256,
    files: packageEntries(files).map((entry) => ({ name: entry.name, bytes: entry.data.length })),
    verified: verdict,
    trust: verdict.trust,
  };
}

/** The version as text (already validated as a semantic version, so safe in a file name). */
function versionText(v: PluginManifest['version']): string {
  const pre = v.preRelease.length === 0 ? '' : `-${v.preRelease.join('.')}`;
  return `${v.major}.${v.minor}.${v.patch}${pre}${v.build === '' ? '' : `+${v.build}`}`;
}
