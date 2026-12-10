// `golpo-plugin pack [path] [--out <file>] [--allow-unsigned]` (REF-109).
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
// Output: success prints the archive, its size and its files on stdout and exits 0; warnings and
// failures go to stderr (a failure lists every problem, `  <code>  <field>: <detail>`) and exit 1,
// having written nothing. Usage mistakes exit 2.
import { pack } from '../package/pack.js';
import type { CommandContext } from '../sign/commands.js';
import { parseArgs } from './args.js';
import { formatError, MANIFEST_FILE } from './validate.js';

export const EXIT_PACK_OK = 0;
export const EXIT_PACK_FAILED = 1;
export const EXIT_PACK_USAGE = 2;

export function packUsage(): string {
  return [
    'Usage: golpo-plugin pack [path] [--out <file>] [--allow-unsigned]',
    '',
    `Packs the plugin into a .golpo archive holding ${MANIFEST_FILE}, the bundle, the icon and the`,
    '`signature` (the last two when present) and nothing else. `path` is the plugin directory (default:',
    `the current directory) or its ${MANIFEST_FILE}.`,
    '',
    '  --out <file>      the archive to write (default: <id>-<version>.golpo in the plugin directory)',
    '  --allow-unsigned  pack a plugin that has no signature without the warning',
    '',
    'The package must pass the same checks as the app\'s installer (manifest rules, bundle and icon hashes,',
    'signature); a signature that does not verify is never packed: run `golpo-plugin build` and',
    '`golpo-plugin sign` again. An unsigned package can be signed afterwards with',
    '`golpo-plugin sign <file>.golpo`. Exit code: 0 packed, 1 failed (nothing written), 2 usage.',
    '',
  ].join('\n');
}

export function packCommand(args: readonly string[], { io, cwd }: CommandContext): number {
  const parsed = parseArgs(args, { values: ['--out'], flags: ['--allow-unsigned'] });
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
  const result = pack({ target: parsed.positionals[0] ?? '.', ...(out === undefined ? {} : { out }), cwd });
  if (!result.ok) {
    const n = result.errors.length;
    io.err([`pack failed: ${n} ${n === 1 ? 'problem' : 'problems'}, nothing was written`, ...result.errors.map(formatError), ''].join('\n'));
    return EXIT_PACK_FAILED;
  }
  if (result.trust.kind === 'unsigned' && !parsed.flags.has('--allow-unsigned')) {
    io.err(
      'warning: the package is unsigned, so the app installs it as unverified; sign it with `golpo-plugin sign <file>.golpo` ' +
        'or pass --allow-unsigned to say that is intended\n',
    );
  }
  io.out(
    [
      `packed ${result.outPath}: ${result.bytes} bytes`,
      `files: ${result.files.map((f) => `${f.name} (${f.bytes} bytes)`).join(', ')}`,
      `bundle sha256: ${result.bundleSha256}`,
      result.trust.kind === 'signed' ? `signed by key id: ${result.trust.keyId}` : 'unsigned: no signature in the package',
      '',
    ].join('\n'),
  );
  return EXIT_PACK_OK;
}
