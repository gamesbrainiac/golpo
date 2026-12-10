// `golpo-plugin init <directory> [--id <id>] [--name <name>] [--capabilities search]` (REF-110).
//
// Creates a new plugin project from templates/default/ (shipped in the package) that validates, builds and
// passes the conformance suite without edits and without the network. The id defaults to the directory's
// name, the display name to its last id segment, capitalised. Both are checked with the manifest validator
// (src/manifest/, the app's rules) before anything is written. The directory must not exist or be empty:
// init never overwrites or deletes a file.
//
// Output (stdout): the created files and the next commands. Failures go to stderr. Exit code: 0 created,
// 1 refused (invalid id or name, non-empty directory, I/O error; nothing written), 2 usage.
import { mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { validateManifestBytes } from '../manifest/validate.js';
import type { CommandContext } from '../sign/commands.js';
import { parseArgs } from './args.js';
import { formatError } from './validate.js';

export const EXIT_CREATED = 0;
export const EXIT_REFUSED = 1;
export const EXIT_INIT_USAGE = 2;

/** The template the default project is copied from, relative to the package root (src/commands and dist/commands are both two levels down). */
const TEMPLATE_DIR = fileURLToPath(new URL('../../templates/default/', import.meta.url));
/** The SDK package root, where the CLI and the type declarations live. */
const SDK_ROOT = fileURLToPath(new URL('../../', import.meta.url));
const CLI_BIN = join(SDK_ROOT, 'bin', 'golpo-plugin.js');
const SDK_MODULE = '@golpo/plugin-sdk';
/** Template files that carry a placeholder in their text; JSON files are changed by parsing, never by text replacement. */
const PLACEHOLDER_ID = '__PLUGIN_ID__';
const PLACEHOLDER_NAME = '__PLUGIN_NAME__';
/** Shipped under a name without the leading dot (npm drops `.gitignore` from packages); written under the real name. */
const RENAMED_FILES: Readonly<Record<string, string>> = { gitignore: '.gitignore' };
/** The capabilities the default template declares. */
const TEMPLATE_CAPABILITIES = ['search'] as const;

export function initUsage(): string {
  return [
    'Usage: golpo-plugin init <directory> [--id <id>] [--name <name>] [--capabilities search]',
    '',
    'Creates a plugin project in <directory>: manifest.json, src/index.ts (a search plugin using',
    'definePlugin), its grants declaration, fixtures/, conformance.json, package.json, tsconfig.json,',
    'README.md and .gitignore. It validates, builds and tests offline (npm run validate, build, test).',
    '',
    '  <directory>          the new project directory; created if missing, must be empty if it exists',
    '  --id <id>            the plugin id (default: the directory name, which must then be a valid id)',
    '  --name <name>        the display name (default: the last segment of the id, capitalised)',
    `  --capabilities <c>   the capabilities to declare; only ${TEMPLATE_CAPABILITIES.join(', ')} is available`,
    '',
    'Exit code: 0 created, 1 refused (invalid id or name, non-empty directory; nothing written), 2 usage.',
    '',
  ].join('\n');
}

/** A double-quoted shell word for `text` (the scripts run with sh on macOS and Linux). */
const shellWord = (text: string): string => `"${text.replace(/["\\$`]/g, '\\$&')}"`;

/** The command the project's scripts run: this SDK's bin under the node that runs it. */
function cliCommand(): string {
  return `${shellWord(process.execPath)} ${shellWord(CLI_BIN)}`;
}

/** The display name default: the last id segment with words capitalised (`org.example.books` gives `Books`). */
export function defaultName(id: string): string {
  const last = id.split('.').pop() ?? id;
  const words = last.split(/[-_\s]+/).filter((w) => w !== '');
  return words.length === 0 ? id : words.map((w) => `${w.charAt(0).toUpperCase()}${w.slice(1)}`).join(' ');
}

/** Every file of the template directory, as a `/`-separated path relative to it, sorted. */
function templateFiles(dir: string = TEMPLATE_DIR, prefix = ''): string[] {
  return readdirSync(dir, { withFileTypes: true })
    .sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))
    .flatMap((entry) => {
      const rel = prefix === '' ? entry.name : `${prefix}/${entry.name}`;
      return entry.isDirectory() ? templateFiles(join(dir, entry.name), rel) : [rel];
    });
}

const readTemplate = (rel: string): string => readFileSync(join(TEMPLATE_DIR, ...rel.split('/')), 'utf8');

/** The file's path in the new project: the template's path, with the renamed top-level files. */
const targetPath = (rel: string): string => RENAMED_FILES[rel] ?? rel;

/** Replaces the id and name placeholders of a text file. */
const fillText = (text: string, id: string, name: string): string => text.split(PLACEHOLDER_ID).join(id).split(PLACEHOLDER_NAME).join(name);

/** Builds the new project's files in memory: relative path to text. Nothing is written here. */
export function projectFiles(id: string, name: string): Map<string, string> {
  const files = new Map<string, string>();
  for (const rel of templateFiles()) {
    const path = targetPath(rel);
    const text = readTemplate(rel);
    if (rel === 'manifest.json') {
      const manifest = JSON.parse(text) as Record<string, unknown>;
      manifest['id'] = id;
      manifest['name'] = name;
      files.set(path, `${JSON.stringify(manifest, null, 2)}\n`);
    } else if (rel === 'package.json') {
      const pkg = JSON.parse(text) as { name: string; scripts: Record<string, string> };
      pkg.name = id;
      const cli = cliCommand();
      pkg.scripts = Object.fromEntries(Object.entries(pkg.scripts).map(([k, v]) => [k, v.replace(/^golpo-plugin /, `${cli} `)]));
      files.set(path, `${JSON.stringify(pkg, null, 2)}\n`);
    } else if (rel === 'tsconfig.json') {
      const tsconfig = JSON.parse(text) as { compilerOptions: { paths: Record<string, string[]> } };
      tsconfig.compilerOptions.paths = {
        [SDK_MODULE]: [SDK_ROOT],
        [`${SDK_MODULE}/host`]: [join(SDK_ROOT, 'types', 'host.d.ts')],
        [`${SDK_MODULE}/entry-points`]: [join(SDK_ROOT, 'types', 'entry-points.d.ts')],
      };
      files.set(path, `${JSON.stringify(tsconfig, null, 2)}\n`);
    } else {
      files.set(path, fillText(text, id, name));
    }
  }
  return files;
}

/** Whether `dir` exists and holds anything; a file in its place counts as not empty. */
function directoryState(dir: string): 'missing' | 'empty' | 'occupied' {
  let stat;
  try {
    stat = statSync(dir);
  } catch {
    return 'missing';
  }
  if (!stat.isDirectory()) return 'occupied';
  return readdirSync(dir).length === 0 ? 'empty' : 'occupied';
}

/** Runs `init` with the arguments after the command name and returns the exit code. */
export function initCommand(args: readonly string[], { io, cwd }: CommandContext): number {
  const parsed = parseArgs(args, { values: ['--id', '--name', '--capabilities'], flags: [] });
  if (typeof parsed === 'string') {
    io.err(`${parsed}\n${initUsage()}`);
    return EXIT_INIT_USAGE;
  }
  if (parsed.help) {
    io.out(initUsage());
    return EXIT_CREATED;
  }
  if (parsed.positionals.length !== 1) {
    io.err(`init takes exactly one directory, got ${parsed.positionals.length}\n${initUsage()}`);
    return EXIT_INIT_USAGE;
  }
  const capabilities = parsed.values.get('--capabilities') ?? TEMPLATE_CAPABILITIES[0];
  if (!(TEMPLATE_CAPABILITIES as readonly string[]).includes(capabilities)) {
    io.err(`unsupported --capabilities ${capabilities}: only ${TEMPLATE_CAPABILITIES.join(', ')} is available\n${initUsage()}`);
    return EXIT_INIT_USAGE;
  }

  const target = parsed.positionals[0] as string;
  const dir = resolve(cwd, target);
  const idGiven = parsed.values.has('--id');
  const id = parsed.values.get('--id') ?? basename(dir);
  const name = parsed.values.get('--name') ?? defaultName(id);

  // The manifest is validated before anything is written, with the same rules and codes as `validate`.
  const files = projectFiles(id, name);
  const manifestCheck = validateManifestBytes(new TextEncoder().encode(files.get('manifest.json') ?? ''));
  if (!manifestCheck.ok) {
    io.err(`cannot create ${target}: the plugin id or name is not valid (nothing was written)\n`);
    for (const error of manifestCheck.errors) io.err(`${formatError(error)}\n`);
    if (!idGiven) io.err(`pass a valid id with --id <id>, or name the directory with one (e.g. org.example.books)\n`);
    return EXIT_REFUSED;
  }

  const state = directoryState(dir);
  if (state === 'occupied') {
    io.err(`refusing to write into ${target}: it exists and is not an empty directory (nothing was written)\n`);
    return EXIT_REFUSED;
  }

  try {
    mkdirSync(dir, { recursive: true });
    for (const [rel, text] of files) {
      const full = join(dir, ...rel.split('/'));
      mkdirSync(dirname(full), { recursive: true });
      writeFileSync(full, text, { flag: 'wx', mode: 0o666 });
    }
  } catch (e) {
    io.err(`cannot create ${target}: ${(e as Error).message}\n`);
    return EXIT_REFUSED;
  }

  const lines = [
    `created ${target} (${id}, ${name}):`,
    ...[...files.keys()].map((rel) => `  ${rel}`),
    '',
    'Next, in that directory:',
    `  cd ${target}`,
    '  npm run validate   # checks manifest.json',
    '  npm run build      # bundles src/index.ts into plugin.js',
    '  npm run test       # runs the conformance suite offline',
  ];
  io.out(`${lines.join('\n')}\n`);
  return EXIT_CREATED;
}
