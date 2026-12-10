// `golpo-plugin keygen` and `golpo-plugin sign` (REF-108).
//
//   golpo-plugin keygen --out <file>
//   golpo-plugin sign [<dir> | <dir>/manifest.json] [--key <file>]
//
// `sign` takes its key from `--key <file>` or from GOLPO_PLUGIN_KEY (the contents
// of a key file, for CI secrets); there is deliberately no option that takes key
// material itself, which would end up in shell history and process listings.
// Unknown options are refused without echoing their values.
import { statSync } from 'node:fs';
import { resolve } from 'node:path';
import { KEY_ENV, KeyError, keygen, resolveSigningKey } from './keys.js';
import { signArchive } from './archive.js';
import { SignError, signUnpacked } from './sign.js';
import { CanonicalJsonError } from './canonical-json.js';

export const EXIT_OK = 0;
export const EXIT_FAILURE = 1;
export const EXIT_USAGE = 2;

export interface CommandIo {
  out(text: string): void;
  err(text: string): void;
}

export interface CommandContext {
  readonly io: CommandIo;
  readonly env: Readonly<Record<string, string | undefined>>;
  /** Directory relative paths resolve against. */
  readonly cwd: string;
  readonly platform?: NodeJS.Platform;
}

export const KEYGEN_USAGE = [
  'Usage: golpo-plugin keygen --out <file>',
  '',
  'Creates an Ed25519 key pair: the private key in <file> (PKCS#8 PEM, readable only by you)',
  'and the key id in <file>.pub. Never overwrites an existing file. Keep the private key out of',
  'version control; for CI, store its contents in the GOLPO_PLUGIN_KEY secret.',
  '',
].join('\n');

export const SIGN_USAGE = [
  'Usage: golpo-plugin sign [<dir> | <dir>/manifest.json | <file>.golpo] [--key <file>]',
  '',
  'Signs the canonical manifest of an unpacked package (default: the current directory) and',
  'writes `signature` beside manifest.json, adding "keyId" to the manifest when it has none.',
  'Given a .golpo archive it does the same inside the archive, replacing it atomically (the',
  'bundle and icon are kept byte for byte; an archive the app would reject is not signed).',
  `The key comes from --key <file> or from the ${KEY_ENV} environment variable (the contents of`,
  'a key file). A key is never accepted as a command-line value.',
  '',
].join('\n');

interface Parsed {
  readonly positionals: string[];
  readonly options: Map<string, string>;
  readonly help: boolean;
}

/** Parses `--name value` / `--name=value` for the allowed value options. Never echoes values. */
function parseArgs(args: readonly string[], valueOptions: readonly string[]): Parsed | string {
  const positionals: string[] = [];
  const options = new Map<string, string>();
  let help = false;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i] as string;
    if (arg === '--help' || arg === '-h') {
      help = true;
      continue;
    }
    if (arg.startsWith('-') && arg !== '-') {
      const eq = arg.indexOf('=');
      const name = eq < 0 ? arg : arg.slice(0, eq);
      if (!valueOptions.includes(name)) {
        // Only the option name is shown: its value could be a pasted key.
        return /^--?[a-z][a-z0-9-]{0,30}$/.test(name) ? `unknown option ${name}` : 'unknown option (not shown)';
      }
      if (options.has(name)) return `${name} given more than once`;
      let value: string | undefined;
      if (eq >= 0) value = arg.slice(eq + 1);
      else {
        value = args[i + 1];
        i++;
      }
      if (value === undefined || value === '') return `${name} needs a value`;
      options.set(name, value);
      continue;
    }
    positionals.push(arg);
  }
  return { positionals, options, help };
}

function failure(io: CommandIo, error: unknown, usage?: string): number {
  if (error instanceof KeyError || error instanceof SignError || error instanceof CanonicalJsonError) {
    const code = error instanceof SignError ? `${error.code}: ` : '';
    io.err(`error: ${code}${error.message}\n`);
    return EXIT_FAILURE;
  }
  if (typeof error === 'string') {
    io.err(`error: ${error}\n${usage ?? ''}`);
    return EXIT_USAGE;
  }
  // Unexpected: report the type only, never a message that might quote input.
  io.err(`error: unexpected ${error instanceof Error ? error.name : 'failure'}\n`);
  return EXIT_FAILURE;
}

const isDirectory = (path: string): boolean => {
  try {
    return statSync(path).isDirectory();
  } catch {
    return false;
  }
};

/** `golpo-plugin keygen`. */
export function keygenCommand(args: readonly string[], context: CommandContext): number {
  const { io } = context;
  const parsed = parseArgs(args, ['--out']);
  if (typeof parsed === 'string') return failure(io, parsed, KEYGEN_USAGE);
  if (parsed.help) {
    io.out(KEYGEN_USAGE);
    return EXIT_OK;
  }
  if (parsed.positionals.length > 0) return failure(io, 'keygen takes no positional arguments', KEYGEN_USAGE);
  const out = parsed.options.get('--out');
  if (out === undefined) return failure(io, 'keygen needs --out <file>, where to write the private key', KEYGEN_USAGE);
  try {
    const result = keygen({
      out: resolve(context.cwd, out),
      ...(context.platform === undefined ? {} : { platform: context.platform }),
    });
    for (const warning of result.warnings) io.err(`warning: ${warning}\n`);
    io.out(
      [
        `wrote private key ${out} (readable only by you; keep it secret and out of version control)`,
        `wrote public key id ${out}.pub`,
        `public key: ${result.publicKey}`,
        `key id: ${result.keyId}`,
        '',
      ].join('\n'),
    );
    return EXIT_OK;
  } catch (error) {
    return failure(io, error);
  }
}

/** `golpo-plugin sign`. */
export function signCommand(args: readonly string[], context: CommandContext): number {
  const { io } = context;
  const parsed = parseArgs(args, ['--key']);
  if (typeof parsed === 'string') return failure(io, parsed, SIGN_USAGE);
  if (parsed.help) {
    io.out(SIGN_USAGE);
    return EXIT_OK;
  }
  if (parsed.positionals.length > 1) return failure(io, 'sign takes at most one package directory', SIGN_USAGE);
  try {
    const keyFile = parsed.options.get('--key');
    const loaded = resolveSigningKey({
      keyFile: keyFile === undefined ? undefined : resolve(context.cwd, keyFile),
      env: context.env,
      ...(context.platform === undefined ? {} : { platform: context.platform }),
    });
    for (const warning of loaded.warnings) io.err(`warning: ${warning}\n`);
    const target = resolve(context.cwd, parsed.positionals[0] ?? '.');
    if (target.endsWith('.golpo') && !isDirectory(target)) {
      const archive = signArchive({ target, key: loaded.key });
      if (archive.addedKeyId) io.out(`added keyId to the manifest in ${archive.archivePath}\n`);
      io.out(
        [
          `signed ${archive.archivePath}${archive.replacedSignature ? ' (replaced its signature)' : ''}`,
          `key id: ${archive.keyId}`,
          `bundle sha256: ${archive.bundleSha256}`,
          '',
        ].join('\n'),
      );
      return EXIT_OK;
    }
    const result = signUnpacked({ target, key: loaded.key });
    if (result.addedKeyId) io.out(`added keyId to ${result.manifestPath}\n`);
    io.out(
      [
        `signed ${result.manifestPath}`,
        `wrote ${result.signaturePath}`,
        `key id: ${result.keyId}`,
        `bundle sha256: ${result.bundleSha256}`,
        '',
      ].join('\n'),
    );
    return EXIT_OK;
  } catch (error) {
    return failure(io, error);
  }
}
