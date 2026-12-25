// `golpo-plugin validate [path]`: the verdict the app's installer would give for
// a plugin's `manifest.json`, with the same accept/reject decision and the same
// error codes (src/manifest/, verified against the shared vectors), and every
// problem reported in one run.
//
// Output (stdout): a valid manifest prints one line and exits 0; an invalid one
// prints a header line and one line per error, `  <code>  <field>: <detail>`
// (the field is left out when the error has none), then exits 1. Usage
// mistakes go to stderr and exit 2. An unreadable manifest is reported like any
// other error (`package.unreadable`, `package.too-large`) and never throws a
// stack trace.
//
// What `validate` does not do yet, by design of the task plan: it checks the
// manifest only. The bundle hash and icon (1.7 build, 1.9 verify), the package
// layout will be added as further
// checks next to `checkManifestFile` and append to the same `errors` and
// `warnings` lists, so one run keeps reporting everything at once.
import { closeSync, openSync, readSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { makeError, type PackageError } from '../manifest/errors.js';
import type { PluginManifest } from '../manifest/parse.js';
import { validateManifestBytes } from '../manifest/validate.js';
import { formatApiVersion, HOST_API } from '../manifest/versions.js';
import { getLimits } from '../policy/limits.js';
import type { CommandContext } from '../sign/commands.js';

/** Exit codes of `validate`: 0 valid, 1 the manifest has errors, 2 usage. */
export const EXIT_VALID = 0;
export const EXIT_INVALID = 1;
export const EXIT_VALIDATE_USAGE = 2;

export const MANIFEST_FILE = 'manifest.json';

export interface ValidationReport {
  /** The file that was read. */
  readonly file: string;
  readonly manifest?: PluginManifest;
  readonly errors: readonly PackageError[];
  readonly warnings: readonly string[];
}

export function validateUsage(): string {
  return [
    'Usage: golpo-plugin validate [path]',
    '',
    `Checks the plugin's ${MANIFEST_FILE} with the same rules and error codes as the Golpo app,`,
    'and reports every problem in one run. `path` is the plugin directory (default: the current',
    `directory) or a ${MANIFEST_FILE} file. Exit code: 0 valid, 1 errors found, 2 usage.`,
    '',
  ].join('\n');
}

/** Reads at most `limit + 1` bytes, so an oversized or endless file is never held in memory. */
function readUpTo(file: string, limit: number): Uint8Array {
  const fd = openSync(file, 'r');
  try {
    const buffer = Buffer.alloc(limit + 1);
    let length = 0;
    while (length < buffer.length) {
      const n = readSync(fd, buffer, length, buffer.length - length, null);
      if (n === 0) break;
      length += n;
    }
    return buffer.subarray(0, length);
  } finally {
    closeSync(fd);
  }
}

function unreadable(file: string, detail: string): PackageError {
  return makeError('package.unreadable', { field: MANIFEST_FILE, detail: `${detail} (${file})` });
}

/**
 * The warning for a manifest whose `apiVersion` is a newer minor (same major) than the host API this SDK targets
 * (HOST_API): the SDK has no types for it. Warnings never change the exit code. A newer major or a retired major is
 * the app's `package.api-too-new` / `package.api-unsupported` verdict, reported when the package is checked.
 */
export function apiMinorWarnings(manifest: PluginManifest): string[] {
  const declared = manifest.apiVersion;
  if (declared.major !== HOST_API.major || declared.minor <= HOST_API.minor) return [];
  const text = formatApiVersion(declared);
  return [
    `apiVersion ${text} is newer than the host API ${formatApiVersion(HOST_API)} this SDK targets: types for API version ${text} are unavailable; update @golpoaudio/plugin-sdk`,
  ];
}

/** Reads and validates the manifest at `target`: a plugin directory or a manifest file. */
export function checkManifestFile(targetPath: string, cwd: string = process.cwd()): ValidationReport {
  const target = resolve(cwd, targetPath);
  let file = target;
  try {
    if (statSync(target).isDirectory()) file = join(target, MANIFEST_FILE);
  } catch {
    return { file, errors: [unreadable(target, 'no such file or directory')], warnings: [] };
  }
  let bytes: Uint8Array;
  try {
    bytes = readUpTo(file, getLimits().manifest.maxManifestBytes);
  } catch (e) {
    const code = (e as { code?: unknown }).code;
    const why = code === 'ENOENT' ? `no ${MANIFEST_FILE} in the plugin directory` : `cannot read the file${typeof code === 'string' ? ` (${code})` : ''}`;
    return { file, errors: [unreadable(file, why)], warnings: [] };
  }
  const result = validateManifestBytes(bytes);
  return result.ok
    ? { file, manifest: result.manifest, errors: [], warnings: apiMinorWarnings(result.manifest) }
    : { file, errors: result.errors, warnings: [] };
}

/** One printable line per error: `  <code>  <field>: <detail>`. */
export function formatError(error: PackageError): string {
  const where = error.field === undefined ? '' : `${error.field}: `;
  const value = error.value !== undefined && error.value !== error.field ? ` [${error.value}]` : '';
  return `  ${error.code}  ${where}${error.detail === '' ? error.message : error.detail}${value}`;
}

export function formatReport(report: ValidationReport): string {
  const lines: string[] = [];
  for (const warning of report.warnings) lines.push(`warning: ${warning}`);
  if (report.errors.length === 0) {
    const m = report.manifest;
    lines.push(`${report.file}: valid${m === undefined ? '' : ` (${m.id} ${m.version.major}.${m.version.minor}.${m.version.patch})`}`);
  } else {
    const n = report.errors.length;
    lines.push(`${report.file}: ${n} ${n === 1 ? 'problem' : 'problems'}`);
    for (const error of report.errors) lines.push(formatError(error));
  }
  return `${lines.join('\n')}\n`;
}

/** Runs `validate` with the arguments after the command name and returns the exit code. */
export function validateCommand(args: readonly string[], { io, cwd }: CommandContext): number {
  const paths: string[] = [];
  for (const arg of args) {
    if (arg === '-h' || arg === '--help') {
      io.out(validateUsage());
      return EXIT_VALID;
    }
    if (arg.startsWith('-')) {
      io.err(`unknown option for validate: ${arg}\n${validateUsage()}`);
      return EXIT_VALIDATE_USAGE;
    }
    paths.push(arg);
  }
  if (paths.length > 1) {
    io.err(`validate takes at most one path, got ${paths.length}\n${validateUsage()}`);
    return EXIT_VALIDATE_USAGE;
  }
  const report = checkManifestFile(paths[0] ?? '.', cwd);
  io.out(formatReport(report));
  return report.errors.length === 0 ? EXIT_VALID : EXIT_INVALID;
}
