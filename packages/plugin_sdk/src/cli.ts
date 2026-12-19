import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildCommand } from './commands/build.js';
import { docsCommand } from './commands/docs.js';
import { initCommand } from './commands/init.js';
import { packCommand } from './commands/pack.js';
import { testCommand } from './commands/test.js';
import { validateCommand } from './commands/validate.js';
import { verifyCommand } from './commands/verify.js';
import { type CommandContext, keygenCommand, signCommand } from './sign/commands.js';

/** Exit codes: 0 success, 1 the command failed, 2 usage or not-yet-implemented command. */
export const EXIT_OK = 0;
export const EXIT_FAILURE = 1;
export const EXIT_USAGE = 2;

/** Commands named by the plugin SDK design. */
export const COMMANDS = ['init', 'validate', 'build', 'keygen', 'sign', 'pack', 'verify', 'test', 'docs'] as const;

/** Commands that exist so far, with their handlers. */
const IMPLEMENTED: Readonly<Record<string, typeof keygenCommand>> = {
  init: initCommand,
  keygen: keygenCommand,
  validate: validateCommand,
  sign: signCommand,
  pack: packCommand,
  verify: verifyCommand,
  docs: docsCommand,
};

/** Commands that need to wait for I/O (esbuild plugins are asynchronous); started with `runAsync`. */
const ASYNC_IMPLEMENTED: Readonly<Record<string, (args: readonly string[], context: CommandContext) => Promise<number>>> = {
  build: buildCommand,
  test: testCommand,
};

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
    'Commands:',
    ...COMMANDS.map((name) => `  ${name}${Object.hasOwn(IMPLEMENTED, name) || Object.hasOwn(ASYNC_IMPLEMENTED, name) ? '' : ' (not implemented yet)'}`),
    '',
    'Options:',
    '  -h, --help     show this help and exit',
    '  -v, --version  print the SDK version and exit',
    '',
  ].join('\n');
}

export interface RunOptions {
  /** Environment the commands read (GOLPO_PLUGIN_KEY); default process.env. */
  readonly env?: Readonly<Record<string, string | undefined>>;
  /** Directory relative paths resolve against; default process.cwd(). */
  readonly cwd?: string;
}

/** Dispatches one command line and returns the process exit code. */
export function run(argv: readonly string[], io: Output = consoleOutput, options: RunOptions = {}): number {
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
  if (Object.hasOwn(ASYNC_IMPLEMENTED, first)) {
    io.err(`${first} runs asynchronously: start it with runAsync() (the golpo-plugin bin does)\n`);
    return EXIT_USAGE;
  }
  const command = Object.hasOwn(IMPLEMENTED, first) ? IMPLEMENTED[first] : undefined;
  if (command !== undefined) {
    return command(argv.slice(1), { io, env: options.env ?? process.env, cwd: options.cwd ?? process.cwd() });
  }
  if ((COMMANDS as readonly string[]).includes(first)) {
    io.err(`command not implemented yet: ${first}\n`);
    return EXIT_USAGE;
  }
  io.err(`unknown command: ${first}\n${usage()}`);
  return EXIT_USAGE;
}

/**
 * Like `run`, and also able to run the commands that wait for I/O (`build`). The
 * `golpo-plugin` bin uses this; `run` stays synchronous for the commands that are.
 */
export async function runAsync(argv: readonly string[], io: Output = consoleOutput, options: RunOptions = {}): Promise<number> {
  const [first] = argv;
  if (first === undefined || !Object.hasOwn(ASYNC_IMPLEMENTED, first)) return run(argv, io, options);
  const command = ASYNC_IMPLEMENTED[first];
  if (command === undefined) return run(argv, io, options);
  return command(argv.slice(1), { io, env: options.env ?? process.env, cwd: options.cwd ?? process.cwd() });
}
