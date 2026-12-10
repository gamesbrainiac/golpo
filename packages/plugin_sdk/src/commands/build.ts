// `golpo-plugin build [path] [--entry <file>] [--out <file>]` (REF-107).
//
// Output: success prints the bundle file, its size and SHA-256 and whether the manifest was
// updated (stdout, exit 0). A failed build prints a header and one line per problem,
// `  <code>  <file>:<line>:<column>: <detail>`, to stderr and exits 1, having changed nothing.
// Usage mistakes go to stderr and exit 2. Warnings (for example a stale signature) go to stderr.
import { resolve } from 'node:path';
import { buildPlugin, humanSize } from '../bundler/build.js';
import type { CommandContext } from '../sign/commands.js';
import { MANIFEST_FILE } from './validate.js';

export const EXIT_BUILD_OK = 0;
export const EXIT_BUILD_FAILED = 1;
export const EXIT_BUILD_USAGE = 2;

export function buildUsage(): string {
  return [
    'Usage: golpo-plugin build [path] [--entry <file>] [--out <file>]',
    '',
    `Bundles the plugin into one JavaScript file beside its ${MANIFEST_FILE} and writes bundle.file and`,
    'bundle.sha256 into the manifest. `path` is the plugin directory (default: the current directory)',
    `or a ${MANIFEST_FILE} file.`,
    '',
    '  --entry <file>  entry module (default: src/index.ts, src/index.js, index.ts or index.js)',
    '  --out <file>    bundle file name beside the manifest (default: bundle.file from the manifest)',
    '',
    'Fails, changing nothing, when the manifest is invalid, a source imports a Node.js built-in, a URL',
    'or something that cannot be bundled, uses eval or the Function constructor, or the bundle is over',
    'the size limit. Exit code: 0 built, 1 build failed, 2 usage.',
    '',
  ].join('\n');
}

/** Runs `build` with the arguments after the command name and returns the exit code. */
export async function buildCommand(args: readonly string[], { io, cwd }: CommandContext): Promise<number> {
  const paths: string[] = [];
  const options = new Map<string, string>();
  for (let i = 0; i < args.length; i++) {
    const arg = args[i] as string;
    if (arg === '-h' || arg === '--help') {
      io.out(buildUsage());
      return EXIT_BUILD_OK;
    }
    if (arg.startsWith('-')) {
      const eq = arg.indexOf('=');
      const name = eq < 0 ? arg : arg.slice(0, eq);
      if (name !== '--entry' && name !== '--out') {
        io.err(`unknown option for build: ${name}\n${buildUsage()}`);
        return EXIT_BUILD_USAGE;
      }
      const value = eq < 0 ? args[++i] : arg.slice(eq + 1);
      if (value === undefined || value === '' || options.has(name)) {
        io.err(`${name} needs exactly one value\n${buildUsage()}`);
        return EXIT_BUILD_USAGE;
      }
      options.set(name, value);
      continue;
    }
    paths.push(arg);
  }
  if (paths.length > 1) {
    io.err(`build takes at most one path, got ${paths.length}\n${buildUsage()}`);
    return EXIT_BUILD_USAGE;
  }

  const entry = options.get('--entry');
  const outFile = options.get('--out');
  const result = await buildPlugin(
    {
      target: paths[0] ?? '.',
      ...(entry === undefined ? {} : { entry: resolve(cwd, entry) }),
      ...(outFile === undefined ? {} : { outFile }),
    },
    cwd,
  );
  for (const warning of result.warnings) io.err(`warning: ${warning}\n`);
  if (!result.ok) {
    const n = result.problems.length;
    const lines = [`build failed: ${n} ${n === 1 ? 'problem' : 'problems'}, nothing was written`];
    for (const p of result.problems) {
      const position = p.line === undefined ? '' : `:${p.line}${p.column === undefined ? '' : `:${p.column}`}`;
      const where = p.file === undefined ? '' : `${p.file}${position}: `;
      lines.push(`  ${p.code}  ${where}${p.message}`);
    }
    io.err(`${lines.join('\n')}\n`);
    return EXIT_BUILD_FAILED;
  }
  io.out(
    [
      `built ${result.bundleFile}: ${result.bytes} bytes (${humanSize(result.bytes)})${result.bundleChanged ? '' : ', unchanged'}`,
      `sha256: ${result.sha256}`,
      result.manifestChanged ? `updated ${result.manifestPath}` : `${result.manifestPath} is already up to date`,
      '',
    ].join('\n'),
  );
  return EXIT_BUILD_OK;
}
