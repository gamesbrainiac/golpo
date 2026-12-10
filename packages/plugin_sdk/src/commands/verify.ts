// `golpo-plugin verify <file.golpo | directory> [--allow-unsigned]` (REF-109, REF-119).
//
// The app's verdict on a package: the archive is read as hostile input with the app's strict
// reader (nothing is extracted), then checked in the app's order (strict manifest, hash
// declarations, manifest rules, signature, bundle and icon hashes) and the first failing stage
// reports its errors with the app's codes (a manifest can have several, all are listed).
//
// A package without a signature is one the app installs as unverified: `verify` reports it as
// unsigned and fails unless `--allow-unsigned` is given. A signed package is reported with its key
// id; the app gives first-party trust only to keys in its own keyring, so `verify` states the key
// and not a trust level. A signature that is missing, malformed or does not verify
// (`package.bad-signature`) is never an unsigned package and fails with or without the flag.
//
// A directory is an unpacked package (`pack --unpacked`, or what a repository or web folder serves):
// only `manifest.json`, the bundle and icon it names and `signature` are read, never through a
// symbolic link, and the same checks run in the same order with the same codes. Other files in the
// directory are never read (the app never fetches them) and are listed as ignored.
//
// Output (stdout): `<file>: valid (<id> <version>)` and details, or `<file>: N problems` and one
// line per error, `  <code>  <field>: <detail>`. Exit code: 0 the app would accept the package (and
// it is signed, or `--allow-unsigned`), 1 not, 2 usage.
import { statSync } from 'node:fs';
import { resolve } from 'node:path';
import { makeError } from '../manifest/errors.js';
import { getLimits } from '../policy/limits.js';
import { FileProblem, readRegularFile } from '../package/files.js';
import { verifyDirectory } from '../package/unpacked.js';
import { type FilesVerdict, verifyArchiveBytes } from '../package/verify.js';
import type { CommandContext } from '../sign/commands.js';
import { parseArgs } from './args.js';
import { formatError } from './validate.js';

export const EXIT_VERIFY_OK = 0;
export const EXIT_VERIFY_FAILED = 1;
export const EXIT_VERIFY_USAGE = 2;

export function verifyUsage(): string {
  return [
    'Usage: golpo-plugin verify <file.golpo | directory> [--allow-unsigned]',
    '',
    'Checks a package the way the Golpo app\'s installer does, with the same error codes: the archive',
    'layout, the manifest, the signature and the bundle and icon hashes. Nothing is extracted. A directory',
    'is an unpacked package: manifest.json, the bundle and icon it names and `signature`, as plain files',
    '(symbolic links are refused; other files are ignored and listed).',
    '',
    '  --allow-unsigned  accept a package that has no signature (the app installs it as unverified)',
    '',
    'A signature that is missing while the manifest names a key, or does not verify, always fails.',
    'Exit code: 0 the app would accept the package, 1 it would not (or it is unsigned without the flag), 2 usage.',
    '',
  ].join('\n');
}

/** Reads `.golpo` at `path` and returns the app's verdict on it. Never throws on bad input. */
export function verifyArchiveFile(path: string): FilesVerdict {
  let bytes: Buffer | undefined;
  try {
    bytes = readRegularFile(path, getLimits().package.maxArchiveBytes, 'the archive', true);
  } catch (e) {
    if (e instanceof FileProblem) return { ok: false, errors: [e.error] };
    throw e;
  }
  if (bytes === undefined) return { ok: false, errors: [makeError('package.unreadable', { detail: 'no such file' })] };
  return verifyArchiveBytes(bytes);
}

export function verifyCommand(args: readonly string[], { io, cwd }: CommandContext): number {
  const parsed = parseArgs(args, { values: [], flags: ['--allow-unsigned'] });
  if (typeof parsed === 'string') {
    io.err(`${parsed}\n${verifyUsage()}`);
    return EXIT_VERIFY_USAGE;
  }
  if (parsed.help) {
    io.out(verifyUsage());
    return EXIT_VERIFY_OK;
  }
  if (parsed.positionals.length !== 1) {
    io.err(`verify takes exactly one package file, got ${parsed.positionals.length}\n${verifyUsage()}`);
    return EXIT_VERIFY_USAGE;
  }
  const file = resolve(cwd, parsed.positionals[0] as string);
  let isDirectory = false;
  try {
    isDirectory = statSync(file).isDirectory();
  } catch {
    // Reported below as package.unreadable.
  }
  const verdict: FilesVerdict & { readonly ignored?: readonly string[] } = isDirectory ? verifyDirectory(file) : verifyArchiveFile(file);
  if (!verdict.ok) {
    const n = verdict.errors.length;
    io.out([`${file}: ${n} ${n === 1 ? 'problem' : 'problems'}`, ...verdict.errors.map(formatError), ''].join('\n'));
    return EXIT_VERIFY_FAILED;
  }
  const m = verdict.manifest;
  const version = `${m.version.major}.${m.version.minor}.${m.version.patch}`;
  const lines = [`${file}: valid (${m.id} ${version})`];
  let code = EXIT_VERIFY_OK;
  if (verdict.trust.kind === 'signed') {
    lines.push(
      `  signed by key id: ${verdict.trust.keyId}`,
      '  the signature verifies; the app gives first-party trust only to keys in its own keyring, otherwise the package is unverified',
    );
  } else if (parsed.flags.has('--allow-unsigned')) {
    lines.push('  unsigned: the package has no signature; accepted because of --allow-unsigned (the app installs it as unverified)');
  } else {
    lines.push(
      '  unsigned: the package has no signature, so the app installs it as unverified',
      isDirectory
        ? '  sign it with `golpo-plugin sign <directory>`, or pass --allow-unsigned to accept an unsigned package'
        : '  sign it with `golpo-plugin sign <file>.golpo`, or pass --allow-unsigned to accept an unsigned package',
    );
    code = EXIT_VERIFY_FAILED;
  }
  lines.push(`  bundle: ${verdict.bundle.file}, ${verdict.bundle.bytes} bytes, sha256 ${verdict.bundle.sha256}`);
  if (verdict.icon !== undefined) {
    lines.push(`  icon: ${verdict.icon.file}, ${verdict.icon.bytes} bytes, sha256 ${verdict.icon.sha256}`);
  }
  if (verdict.ignored !== undefined && verdict.ignored.length > 0) {
    lines.push(`  ignored (not part of the package; the app never fetches them): ${verdict.ignored.join(', ')}`);
  }
  io.out(`${lines.join('\n')}\n`);
  return code;
}
