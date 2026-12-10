import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runValidate } from './commands/validate.js';

/** Exit codes: 0 success, 2 usage or not-yet-implemented command. */
export const EXIT_OK = 0;
export const EXIT_USAGE = 2;

/** Commands named by the plugin SDK design. Only the dispatcher exists so far. */
export const COMMANDS = ['init', 'validate', 'build', 'keygen', 'sign', 'pack', 'verify', 'test'] as const;

export interface Output {
  out(text: string): void;
  err(text: string): void;
}

export const consoleOutput: Output = {
  out: (text) => process.stdout.write(text),
  err: (text) => process.stderr.write(text),
};

/** Reads the `version` field of the SDK's package.json (one directory above src/ or dist/). */
export function readVersion(): string {
  const file = join(dirname(fileURLToPath(import.meta.url)), '..', 'package.json');
  const pkg = JSON.parse(readFileSync(file, 'utf8')) as { version?: unknown };
  if (typeof pkg.version !== 'string') throw new Error(`no version in ${file}`);
  return pkg.version;
}

export function usage(): string {
  return [
    'Usage: golpo-plugin <command> [options]',
    '',
    'Commands (not implemented yet, except validate):',
    ...COMMANDS.map((name) => `  ${name}`),
    '',
    'Options:',
    '  -h, --help     show this help and exit',
    '  -v, --version  print the SDK version and exit',
    '',
  ].join('\n');
}

/** Dispatches one command line and returns the process exit code. */
export function run(argv: readonly string[], io: Output = consoleOutput): number {
  const [first] = argv;
  if (first === undefined) {
    io.err(usage());
    return EXIT_USAGE;
  }
  if (first === '--help' || first === '-h') {
    io.out(usage());
    return EXIT_OK;
  }
  if (first === '--version' || first === '-v') {
    io.out(`${readVersion()}\n`);
    return EXIT_OK;
  }
  if (first === 'validate') return runValidate(argv.slice(1), io);
  if ((COMMANDS as readonly string[]).includes(first)) {
    io.err(`command not implemented yet: ${first}\n`);
    return EXIT_USAGE;
  }
  io.err(`unknown command: ${first}\n${usage()}`);
  return EXIT_USAGE;
}
