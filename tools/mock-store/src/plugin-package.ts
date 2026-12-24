import { lstatSync, readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

export const PLUGIN_ID = 'org.golpo.mockstore';

/** The archive file name and the unpacked folder name inside the plugin folder. */
export const PACKAGE_FILE = `${PLUGIN_ID}.golpo`;

/** Largest file served; the built package is about 32 KB, so this only stops a mistaken mount. */
export const MAX_SERVED_BYTES = 4 * 1024 * 1024;

function manifestVersion(file: string): string | null {
  try {
    const m = JSON.parse(readFileSync(file, 'utf8')) as { id?: unknown; version?: unknown };
    return m.id === PLUGIN_ID && typeof m.version === 'string' ? m.version : null;
  } catch {
    return null;
  }
}

/**
 * Says why the built package in `pluginDir` no longer matches the plugin source's manifest (`sourceManifest`),
 * or null when it matches or there is no source to compare with (the container image holds no source). It
 * compares the id and version; the tests also compare the whole build byte for byte.
 */
export function stalePackageReason(pluginDir: string, sourceManifest: string): string | null {
  const source = manifestVersion(sourceManifest);
  if (source === null) return null;
  const built = manifestVersion(join(pluginDir, PLUGIN_ID, 'manifest.json'));
  if (built === null) return `no built package in ${pluginDir}; run: sh tools/mock-store/scripts/build-plugin.sh`;
  if (built !== source) return `the built package is version ${built} but the plugin source is ${source}; run: sh tools/mock-store/scripts/build-plugin.sh`;
  return null;
}

/** Names of the regular files (never symbolic links) directly in `dir`; empty when it cannot be read. */
export function regularFiles(dir: string): string[] {
  try {
    return readdirSync(dir).filter((name) => {
      try {
        return lstatSync(join(dir, name)).isFile();
      } catch {
        return false;
      }
    });
  } catch {
    return [];
  }
}
