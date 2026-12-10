// Reading the files of a package directory (a plugin project for `pack`, an unpacked package for
// `verify`): only the files the layout names are read, bounded by the limits, never through a
// symbolic link, and every file gets the reader's content checks (archive.ts).
import { join } from 'node:path';
import { makeError } from '../manifest/errors.js';
import { getLimits } from '../policy/limits.js';
import { checkEntryContent, manifestFileNames, MANIFEST_ENTRY, type PackageFiles, SIGNATURE_ENTRY } from './archive.js';
import { FileProblem, readRegularFile } from './files.js';

/** Reads the files of `dir` the layout names (manifest, the bundle and icon it names, signature). Throws ArchiveError or FileProblem. */
export function gatherPackageFiles(dir: string): PackageFiles {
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
