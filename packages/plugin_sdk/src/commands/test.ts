// `golpo-plugin test [--conformance] [path] [--json] [--no-build] [--fixtures <dir>] [--config <file>] [--live <file>]` (REF-114, --live REF-514).
//
// Runs the conformance suite (src/conformance/) against the plugin: for every capability the manifest declares,
// checks that the entry points exist, return results the app's validators accept, report failures with
// host.PluginError, stay within the sandbox limits and behave consistently (stable ids, paging that pages, no
// double charge for one confirmation token). Capabilities the manifest does not declare are not checked.
//
// Inputs: the plugin directory (manifest.json and the bundle it names; `build` runs first unless --no-build or
// the project has no source entry), `fixtures/` for the answers to host.fetch (the suite never uses the network;
// --fixtures names another directory) and the optional `conformance.json` with sample queries and ids (--config).
// Output (stdout): the report, or with --json one JSON document; problems that stopped the run go to stderr.
// Exit code: 0 every check passed (warnings do not fail), 1 a check failed, 2 the suite could not run (usage,
// invalid manifest, build failure, stale or missing bundle, unreadable fixtures or configuration).
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { buildPlugin } from '../bundler/build.js';
import { CONFORMANCE_CONFIG_FILE, ConformanceConfigError, formatReport, loadConformanceConfig, reportJson, runConformance } from '../conformance/index.js';
import { FixtureError } from '../harness/fixtures.js';
import { LiveConfigError, parseLiveConfig } from '../harness/live-transport.js';
import { IncompatibleApiError } from '../harness/mock-host.js';
import type { CommandContext } from '../sign/commands.js';
import { parseArgs } from './args.js';
import { checkManifestFile, formatError, MANIFEST_FILE } from './validate.js';

export const EXIT_CONFORMANT = 0;
export const EXIT_NOT_CONFORMANT = 1;
export const EXIT_TEST_UNUSABLE = 2;

export function testUsage(): string {
  return [
    'Usage: golpo-plugin test [--conformance] [path] [--json] [--no-build] [--fixtures <dir>] [--config <file>] [--live <file>]',
    '',
    'Runs the conformance suite: for every capability the manifest declares, the plugin is loaded in the',
    "harness (the app's engine, limits and host rules) and its entry points are called the way the app calls",
    'them. It checks the entry points exist, results pass the app\'s validators, failures are host.PluginError,',
    'limits hold, ids and paging are stable and a confirmation token never charges twice. A capability the',
    'manifest does not declare is not checked.',
    '',
    `  path            the plugin directory (default: the current directory) or its ${MANIFEST_FILE}`,
    '  --json          print the report as JSON',
    '  --no-build      test the bundle that is there instead of building first',
    '  --fixtures <d>  directory of host.fetch fixtures (default: fixtures/ beside the manifest)',
    `  --config <f>    sample queries, ids and expected errors (default: ${CONFORMANCE_CONFIG_FILE} beside the manifest, if any)`,
    '',
    '  --live <f>      run against a service on this machine instead of fixtures (the mock store started as plain Node):',
    '                  <f> names the development CA, the loopback address and port of each allowlisted host, and the seeded',
    '                  account the sign-in sheet uses. A harness option only: the app has none, and the plugin\'s own',
    '                  requests still need https, the allowlist and port 443.',
    '',
    'Without --live the suite never uses the network: every request the plugin makes must be answered by a fixture.',
    'Exit code: 0 every check passed (warnings do not fail), 1 a check failed, 2 the suite could not run.',
    '',
  ].join('\n');
}

const sha256 = (bytes: Uint8Array): string => createHash('sha256').update(bytes).digest('hex');

/** Runs `test` with the arguments after the command name and returns the exit code. */
export async function testCommand(args: readonly string[], { io, cwd }: CommandContext): Promise<number> {
  const parsed = parseArgs(args, { values: ['--fixtures', '--config', '--live'], flags: ['--conformance', '--json', '--no-build'] });
  if (typeof parsed === 'string') {
    io.err(`${parsed}\n${testUsage()}`);
    return EXIT_TEST_UNUSABLE;
  }
  if (parsed.help) {
    io.out(testUsage());
    return EXIT_CONFORMANT;
  }
  // The conformance suite is the only suite, so a plain `test` runs it; `--conformance` stays as an explicit spelling.
  if (parsed.positionals.length > 1) {
    io.err(`test takes at most one path, got ${parsed.positionals.length}\n${testUsage()}`);
    return EXIT_TEST_UNUSABLE;
  }
  const target = parsed.positionals[0] ?? '.';

  try {
    // 1. Build first, so the suite tests the code the author just wrote; a project with no source tests its bundle.
    if (!parsed.flags.has('--no-build')) {
      const built = await buildPlugin({ target }, cwd);
      for (const w of built.warnings) io.err(`warning: ${w}\n`);
      const onlyNoEntry = !built.ok && built.problems.length > 0 && built.problems.every((p) => p.code === 'build.no-entry');
      if (!built.ok && !onlyNoEntry) {
        io.err(`build failed, so there is nothing to test:\n${built.problems.map((p) => `  ${p.code}  ${p.file === undefined ? '' : `${p.file}: `}${p.message}`).join('\n')}\n`);
        return EXIT_TEST_UNUSABLE;
      }
    }

    // 2. The manifest and the bundle it names.
    const report = checkManifestFile(target, cwd);
    if (report.manifest === undefined) {
      io.err(`${report.file}: ${report.errors.length} problem(s)\n${report.errors.map(formatError).join('\n')}\n`);
      return EXIT_TEST_UNUSABLE;
    }
    const manifest = report.manifest;
    const dir = dirname(report.file);
    const bundleFile = join(dir, manifest.bundle.file);
    if (!existsSync(bundleFile)) {
      io.err(`the bundle ${manifest.bundle.file} does not exist: run golpo-plugin build first\n`);
      return EXIT_TEST_UNUSABLE;
    }
    const bundle = readFileSync(bundleFile);
    if (sha256(bundle) !== manifest.bundle.sha256) {
      io.err(`${manifest.bundle.file} does not match bundle.sha256 of the manifest: run golpo-plugin build, or drop --no-build\n`);
      return EXIT_TEST_UNUSABLE;
    }

    // 3. The author's inputs.
    const configOption = parsed.values.get('--config');
    const config = loadConformanceConfig(configOption === undefined ? join(dir, CONFORMANCE_CONFIG_FILE) : resolve(cwd, configOption), configOption !== undefined);
    const fixturesOption = parsed.values.get('--fixtures');
    const fixturesDir = fixturesOption === undefined ? join(dir, 'fixtures') : resolve(cwd, fixturesOption);

    const liveOption = parsed.values.get('--live');
    const liveFile = liveOption === undefined ? undefined : resolve(cwd, liveOption);
    const live = liveFile === undefined ? undefined : parseLiveConfig(existsSync(liveFile) ? readFileSync(liveFile, 'utf8') : '', liveFile);

    // 4. The suite.
    const result = await runConformance({ manifest, bundle }, { config, fixturesDir, ...(live === undefined ? {} : { live }) });
    io.out(parsed.flags.has('--json') ? reportJson(result) : formatReport(result));
    return result.ok ? EXIT_CONFORMANT : EXIT_NOT_CONFORMANT;
  } catch (e) {
    if (e instanceof ConformanceConfigError || e instanceof LiveConfigError || e instanceof FixtureError || e instanceof IncompatibleApiError) {
      io.err(`${e.message}\n`);
      return EXIT_TEST_UNUSABLE;
    }
    throw e;
  }
}
