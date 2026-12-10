// `golpo-plugin pack [path] [--out <file>] [--allow-unsigned] [--sign [--key <file>]] [--unpacked --out <dir>]` (REF-109, REF-119).
//
// Writes the plugin's `.golpo` package: `manifest.json`, the bundle, the icon when there is one and
// the `signature` when there is one, nothing else, in a fixed order with fixed header fields (the
// same inputs give the same bytes). The package must pass the app's own checks (layout, manifest
// rules, hashes, signature) or nothing is written.
//
// `--allow-unsigned`: a plugin without a `signature` is packed as an unsigned package either way
// (sign the archive afterwards with `golpo-plugin sign <file>.golpo`); the flag says that is
// intended and silences the warning. A `signature` that does not verify is never packed, flag or not.
//
// `--sign`: signs while packing, exactly as `golpo-plugin sign` would (key from `--key <file>` or the
// GOLPO_PLUGIN_KEY environment variable; adds `keyId` to the manifest if it has none; replaces an
// existing signature). The key is never printed. `--key` without `--sign` is a usage error.
//
// `--unpacked`: writes the unpacked form into the directory given by `--out` (required): the same
// files and bytes the archive would hold, as plain files (`manifest.json`, the bundle, the icon and
// the `signature`), after filling in a missing `bundle.sha256`/`icon.sha256`. The directory must be
// new or empty; nothing in it is replaced or deleted.
//
// Output: success prints the archive, its size and its files on stdout and exits 0; warnings and
// failures go to stderr (a failure lists every problem, `  <code>  <field>: <detail>`) and exit 1,
// having written nothing. Usage mistakes exit 2.
import { resolve } from 'node:path';
import { pack } from '../package/pack.js';
import type { CommandContext } from '../sign/commands.js';
import { KEY_ENV, KeyError, resolveSigningKey, type SigningKey } from '../sign/keys.js';
import { SignError } from '../sign/sign.js';
import { parseArgs } from './args.js';
import { formatError, MANIFEST_FILE } from './validate.js';


export const EXIT_PACK_OK = 0;
export const EXIT_PACK_FAILED = 1;
export const EXIT_PACK_USAGE = 2;

export function packUsage(): string {
  return [
    'Usage: golpo-plugin pack [path] [--out <file>] [--allow-unsigned] [--sign [--key <file>]]',
    '       golpo-plugin pack [path] --unpacked --out <dir> [--allow-unsigned] [--sign [--key <file>]]',
    '',
    `Packs the plugin into a .golpo archive holding ${MANIFEST_FILE}, the bundle, the icon and the`,
    '`signature` (the last two when present) and nothing else. `path` is the plugin directory (default:',
    `the current directory) or its ${MANIFEST_FILE}.`,
    '',
    '  --out <file>      the archive to write (default: <id>-<version>.golpo in the plugin directory)',
    '  --allow-unsigned  pack a plugin that has no signature without the warning',
    '  --sign            sign the package as `golpo-plugin sign` does (adds keyId, replaces a signature)',
    `  --key <file>      the signing key file; without it ${KEY_ENV} (a key file's contents) is used.`,
    '                    A key is never accepted as a command-line value',
    '  --unpacked        write the unpacked form instead: plain files in the directory given by --out',
    `                    (${MANIFEST_FILE}, the bundle, the icon and the signature), byte-equal to the archive's`,
    '                    contents, with a missing bundle.sha256 filled in. The directory must be new or empty;',
    '                    nothing is replaced or deleted. Serve it from a repository or web folder',
    '',
    'The package must pass the same checks as the app\'s installer (manifest rules, bundle and icon hashes,',
    'signature); a signature that does not verify is never packed: run `golpo-plugin build` and',
    '`golpo-plugin sign` again. An unsigned package can be signed afterwards with',
    '`golpo-plugin sign <file>.golpo`. Exit code: 0 packed, 1 failed (nothing written), 2 usage.',
    '',
  ].join('\n');
}

export function packCommand(args: readonly string[], { io, cwd, env, platform }: CommandContext): number {
  const parsed = parseArgs(args, { values: ['--out', '--key'], flags: ['--allow-unsigned', '--sign', '--unpacked'] });
  if (typeof parsed === 'string') {
    io.err(`${parsed}\n${packUsage()}`);
    return EXIT_PACK_USAGE;
  }
  if (parsed.help) {
    io.out(packUsage());
    return EXIT_PACK_OK;
  }
  if (parsed.positionals.length > 1) {
    io.err(`pack takes at most one path, got ${parsed.positionals.length}\n${packUsage()}`);
    return EXIT_PACK_USAGE;
  }
  const out = parsed.values.get('--out');
  const unpacked = parsed.flags.has('--unpacked');
  const sign = parsed.flags.has('--sign');
  const usageError = (message: string): number => {
    io.err(`${message}\n${packUsage()}`);
    return EXIT_PACK_USAGE;
  };
  if (parsed.values.has('--key') && !sign) return usageError('--key is only used with --sign');
  if (sign && parsed.flags.has('--allow-unsigned')) return usageError('--sign and --allow-unsigned contradict each other');
  if (unpacked && out === undefined) return usageError('--unpacked needs --out <directory>');
  let key: SigningKey | undefined;
  if (sign) {
    try {
      const keyFile = parsed.values.get('--key');
      const loaded = resolveSigningKey({
        keyFile: keyFile === undefined ? undefined : resolve(cwd, keyFile),
        env,
        ...(platform === undefined ? {} : { platform }),
      });
      for (const warning of loaded.warnings) io.err(`warning: ${warning}\n`);
      key = loaded.key;
    } catch (error) {
      if (error instanceof KeyError) {
        io.err(`error: ${error.message}\n`);
        return EXIT_PACK_FAILED;
      }
      throw error;
    }
  }
  let result;
  try {
    result = pack({
      target: parsed.positionals[0] ?? '.',
      ...(out === undefined ? {} : { out }),
      cwd,
      ...(unpacked ? { unpacked } : {}),
      ...(key === undefined ? {} : { key }),
    });
  } catch (error) {
    if (error instanceof SignError) {
      io.err(`pack failed: nothing was written\n  ${error.code}${error.field === undefined ? '' : `  ${error.field}`}: ${error.message}\n`);
      return EXIT_PACK_FAILED;
    }
    throw error;
  }
  if (!result.ok) {
    const n = result.errors.length;
    io.err([`pack failed: ${n} ${n === 1 ? 'problem' : 'problems'}, nothing was written`, ...result.errors.map(formatError), ''].join('\n'));
    return EXIT_PACK_FAILED;
  }
  if (result.trust.kind === 'unsigned' && !parsed.flags.has('--allow-unsigned')) {
    io.err(
      `warning: the package is unsigned, so the app installs it as unverified; sign it with ${
        unpacked ? '--sign (or `golpo-plugin sign <directory>`)' : '`golpo-plugin sign <file>.golpo`'
      } or pass --allow-unsigned to say that is intended\n`,
    );
  }
  io.out(
    [
      `${unpacked ? 'wrote unpacked package' : 'packed'} ${result.outPath}: ${result.bytes} bytes`,
      `files: ${result.files.map((f) => `${f.name} (${f.bytes} bytes)`).join(', ')}`,
      `bundle sha256: ${result.bundleSha256}`,
      result.trust.kind === 'signed' ? `signed by key id: ${result.trust.keyId}` : 'unsigned: no signature in the package',
      '',
    ].join('\n'),
  );
  return EXIT_PACK_OK;
}
