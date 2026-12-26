// The deterministic bundling step of `golpo-plugin build`: esbuild's JavaScript API with one
// fixed configuration, plus an esbuild plugin that enforces the sandbox rules while resolving
// and loading every module.
//
// Bundle shape (what the app's sandbox needs; see README "Bundle shape"): the app evaluates
// the file once as a strict classic script and then looks up every entry point as an OWN DATA
// PROPERTY of the global object holding a function. So the output is an IIFE (nothing leaks
// as a top-level `var`) whose last statements define the entry points on `globalThis`: each
// named export of the entry module, and each member of an `export default { ... }` object
// (`definePlugin(declaration, {...})` returns its second argument). A name that already exists on `globalThis`,
// or is exported twice, throws when the bundle loads instead of silently shadowing it.
//
// Determinism: the output depends only on the source files' contents and relative layout,
// the pinned esbuild version and this configuration. Nothing here reads the clock, the
// locale, the environment (`define` is fixed, `nodePaths` is empty) or file-system order;
// `charset: 'ascii'` keeps the bytes independent of any encoding; the project directory is
// resolved through symlinks and every path esbuild prints is relative to it.
import { readFile } from 'node:fs/promises';
import { existsSync, realpathSync } from 'node:fs';
import { extname, isAbsolute, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { BuildFailure, Message, Plugin } from 'esbuild';
import { scanSource } from './scan.js';
import { bannedSpecifierReason } from './specifiers.js';

/** One thing wrong with the plugin's sources, with the app-style code. */
export interface BuildProblem {
  readonly code: string;
  /** Path relative to the project directory, with `/` separators; absent for project-wide problems. */
  readonly file?: string;
  readonly line?: number;
  readonly column?: number;
  readonly message: string;
}

export interface BundleResult {
  /** The bundle text; absent when esbuild failed outright. */
  readonly code?: string;
  readonly problems: readonly BuildProblem[];
  /** Non-fatal esbuild messages, as `file:line: text`. */
  readonly warnings: readonly string[];
  /** Absolute (real) paths of every file that went into the bundle. */
  readonly inputs: readonly string[];
}

/**
 * The specifiers a plugin imports `definePlugin` from. The root name is what the types and the docs use; the
 * `/plugin` subpath is the same module for code that wants to say it needs only the run-time part.
 */
export const SDK_MODULE = '@golpoaudio/plugin-sdk';
export const SDK_PLUGIN_MODULE = '@golpoaudio/plugin-sdk/plugin';

/**
 * The run-time module behind those specifiers: `src/plugin/define-plugin.ts` of this package (its compiled
 * `dist/plugin/define-plugin.js` when the CLI runs). It is bundled as it is, so the sandbox gets the real
 * `definePlugin` and nothing else of the SDK: that module imports nothing, and the Node-side code (harness,
 * CLI, this bundler) is never reachable from a plugin bundle.
 */
export function sdkRuntimeFile(): string {
  for (const name of ['../plugin/define-plugin.js', '../plugin/define-plugin.ts']) {
    const file = fileURLToPath(new URL(name, import.meta.url));
    if (existsSync(file)) return file;
  }
  throw new Error('the SDK run-time module plugin/define-plugin is missing from the installed package');
}

const SCRIPT_EXTENSIONS: Readonly<Record<string, 'js' | 'ts' | 'jsx' | 'tsx'>> = {
  '.js': 'js',
  '.mjs': 'js',
  '.cjs': 'js',
  '.ts': 'ts',
  '.mts': 'ts',
  '.cts': 'ts',
  '.jsx': 'jsx',
  '.tsx': 'tsx',
};

const posix = (path: string): string => (sep === '/' ? path : path.split(sep).join('/'));

/** The project-relative form of `file` (absolute or already relative), always with `/`. */
export function displayPath(projectDir: string, file: string): string {
  return posix(isAbsolute(file) ? relative(projectDir, file) : file);
}

/** The text of the entry module that turns the plugin's exports into global entry points. */
function entryGlue(entryFile: string): string {
  return [
    `import * as entryModule from ${JSON.stringify(entryFile)};`,
    'const entryPoints = Object.create(null);',
    'function addEntryPoint(name, value, origin) {',
    '  if (name in entryPoints) throw new Error("golpo-plugin: entry point " + name + " is exported twice (" + origin + ")");',
    '  if (name in globalThis) throw new Error("golpo-plugin: entry point " + name + " would replace an existing global");',
    '  entryPoints[name] = value;',
    '}',
    'for (const name of Object.keys(entryModule)) {',
    '  if (name !== "default") addEntryPoint(name, entryModule[name], "named export");',
    '}',
    'const defaultExport = entryModule.default;',
    'if (defaultExport !== null && typeof defaultExport === "object") {',
    '  for (const name of Object.keys(defaultExport)) addEntryPoint(name, defaultExport[name], "default export");',
    '}',
    'for (const name of Object.keys(entryPoints)) {',
    '  Object.defineProperty(globalThis, name, { value: entryPoints[name], writable: true, enumerable: true, configurable: true });',
    '}',
    '',
  ].join('\n');
}

function messageProblem(projectDir: string, message: Message, fallbackCode: string): BuildProblem {
  const location = message.location;
  const unresolved = message.text.startsWith('Could not resolve');
  return {
    code: unresolved ? 'build.unresolved-import' : fallbackCode,
    ...(location === null ? {} : { file: displayPath(projectDir, location.file), line: location.line, column: location.column + 1 }),
    message: unresolved
      ? `${message.text}; the plugin must bundle all of its code, so install the package or fix the path`
      : message.text,
  };
}

export interface BundleOptions {
  /** The project directory (any spelling; it is resolved through symlinks here). */
  readonly projectDir: string;
  /** The entry module, absolute. */
  readonly entry: string;
}

/** Bundles the plugin. Never throws for problems in the plugin's sources; they come back in `problems`. */
export async function bundlePlugin(options: BundleOptions): Promise<BundleResult> {
  const projectDir = realpathSync(options.projectDir);
  const entry = realpathSync(options.entry);
  const problems: BuildProblem[] = [];
  const importSites = new Map<string, readonly { specifier: string; line: number; column: number }[]>();

  const plugin: Plugin = {
    name: 'golpo-plugin-build',
    setup(b) {
      // Both specifiers are one module (one copy in the bundle).
      b.onResolve({ filter: /^@golpoaudio\/plugin-sdk(\/plugin)?$/ }, () => ({ path: SDK_MODULE, namespace: 'golpo-sdk' }));
      b.onLoad({ filter: /.*/, namespace: 'golpo-sdk' }, async () => {
        const file = sdkRuntimeFile();
        return { contents: await readFile(file, 'utf8'), loader: extname(file) === '.ts' ? 'ts' : 'js', resolveDir: projectDir };
      });

      b.onResolve({ filter: /.*/ }, (args) => {
        if (args.kind === 'entry-point' || args.namespace !== 'file') return undefined;
        const reason = bannedSpecifierReason(args.path);
        if (reason === undefined) return undefined;
        const sites = (importSites.get(args.importer) ?? []).filter((s) => s.specifier === args.path);
        const file = displayPath(projectDir, args.importer);
        const message = `import of ${JSON.stringify(args.path)} ${reason}`;
        if (sites.length === 0) problems.push({ code: 'build.banned-import', file, message });
        for (const site of sites) {
          problems.push({ code: 'build.banned-import', file, line: site.line, column: site.column, message });
        }
        // Keep going with the import marked external, so every problem is found in one pass.
        return { path: args.path, external: true };
      });

      b.onLoad({ filter: /.*/, namespace: 'file' }, async (args) => {
        const loader = SCRIPT_EXTENSIONS[extname(args.path).toLowerCase()];
        if (loader === undefined) return undefined;
        const contents = await readFile(args.path, 'utf8');
        const file = displayPath(projectDir, args.path);
        const scan = scanSource(contents);
        importSites.set(args.path, scan.imports);
        for (const use of scan.evalUses) {
          problems.push({
            code: 'build.eval',
            file,
            line: use.line,
            column: use.column,
            message: `${use.what} evaluates code from a string: it cannot be reviewed or signed with the plugin, so a plugin may not use it`,
          });
        }
        for (const use of scan.dynamicLoads) {
          problems.push({ code: 'build.dynamic-import', file, line: use.line, column: use.column, message: use.what });
        }
        return { contents, loader };
      });
    },
  };

  // Loaded on first use, so the other commands start without loading esbuild.
  const { build } = await import('esbuild');
  let code: string | undefined;
  const inputs: string[] = [];
  let warnings: Message[] = [];
  try {
    const result = await build({
      stdin: { contents: entryGlue(entry), resolveDir: projectDir, sourcefile: 'golpo-entry.js', loader: 'js' },
      absWorkingDir: projectDir,
      bundle: true,
      write: false,
      metafile: true,
      format: 'iife',
      platform: 'neutral',
      target: 'es2020',
      charset: 'ascii',
      legalComments: 'none',
      sourcemap: false,
      splitting: false,
      minify: false,
      treeShaking: true,
      keepNames: false,
      packages: 'bundle',
      external: [],
      nodePaths: [],
      mainFields: ['module', 'main'],
      conditions: ['module'],
      define: { 'process.env.NODE_ENV': '"production"' },
      banner: { js: '"use strict";' },
      logLevel: 'silent',
      plugins: [plugin],
    });
    code = result.outputFiles[0]?.text;
    warnings = result.warnings;
    for (const input of Object.keys(result.metafile.inputs)) {
      // Virtual inputs (the entry glue, the SDK shim) are not files; skip what does not exist.
      const file = isAbsolute(input) ? input : resolve(projectDir, input);
      if (existsSync(file)) inputs.push(realpathSync(file));
    }
  } catch (error) {
    const failure = error as Partial<BuildFailure>;
    if (!Array.isArray(failure.errors)) throw error;
    for (const message of failure.errors) problems.push(messageProblem(projectDir, message, 'build.error'));
    warnings = failure.warnings ?? [];
  }

  // esbuild's own direct-eval warning backs up the scan (same line: reported once).
  const evalLines = new Set(problems.filter((p) => p.code === 'build.eval').map((p) => `${p.file}:${p.line}`));
  for (const w of warnings) {
    if (w.id !== 'direct-eval' || w.location === null) continue;
    const file = displayPath(projectDir, w.location.file);
    if (evalLines.has(`${file}:${w.location.line}`)) continue;
    problems.push({
      code: 'build.eval',
      file,
      line: w.location.line,
      column: w.location.column + 1,
      message: 'direct `eval` evaluates code from a string: it cannot be reviewed or signed with the plugin, so a plugin may not use it',
    });
  }

  return {
    ...(code === undefined ? {} : { code }),
    problems: sortProblems(problems),
    warnings: warnings
      .filter((w) => w.id !== 'direct-eval')
      .map((w) => (w.location === null ? w.text : `${displayPath(projectDir, w.location.file)}:${w.location.line}: ${w.text}`))
      .sort(),
    inputs: inputs.sort(),
  };
}

/** Stable order and no duplicates: file, line, column, code, message. */
export function sortProblems(problems: readonly BuildProblem[]): BuildProblem[] {
  const seen = new Set<string>();
  const unique = problems.filter((p) => {
    const key = JSON.stringify([p.code, p.file, p.line, p.column, p.message]);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
  const compare = (a: string | number | undefined, b: string | number | undefined): number =>
    a === b ? 0 : a === undefined ? -1 : b === undefined ? 1 : a < b ? -1 : 1;
  return unique.sort(
    (a, b) =>
      compare(a.file, b.file) || compare(a.line, b.line) || compare(a.column, b.column) || compare(a.code, b.code) || compare(a.message, b.message),
  );
}
