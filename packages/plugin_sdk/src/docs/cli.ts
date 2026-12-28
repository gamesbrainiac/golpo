import { resolve } from 'node:path';
import { layoutFor } from './paths.js';
import { buildDocs, landingSourcesFor } from './site.js';

export interface CliDefaults {
  /** The docs source folder used when `--docs` is not given. */
  readonly docs: string;
  /** The output folder used when `--out` is not given. */
  readonly out: string;
}

const USAGE = `usage: npm run docs:build -- [--docs <docs/plugins folder>] [--out <output folder>] [--landing]

Builds the plugin author docs to static HTML. With --landing it also writes the project landing page as index.html
(make docs-site); the docs start page is README.html either way, and without --landing index.html is a copy of it. Exit codes: 0 built, 1 the docs have
problems (printed as <page>:<line>: <message>; nothing is written), 2 bad arguments.`;

type Write = (text: string) => void;

/** Runs the docs build from command-line arguments. Returns the process exit code. */
export function runDocsBuildCli(
  argv: readonly string[],
  defaults: CliDefaults,
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): number {
  let docs = defaults.docs;
  let out = defaults.out;
  let withLanding = false;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${USAGE}\n`);
      return 0;
    }
    if (arg === '--landing') {
      withLanding = true;
      continue;
    }
    const match = /^--(docs|out)(?:=(.*))?$/.exec(arg);
    if (!match) {
      stderr(`unknown argument: ${arg}\n${USAGE}\n`);
      return 2;
    }
    const value = match[2] ?? argv[++i];
    if (value === undefined || value === '') {
      stderr(`--${match[1] ?? ''} needs a folder\n`);
      return 2;
    }
    if (match[1] === 'docs') docs = resolve(value);
    else out = resolve(value);
  }

  const result = buildDocs({ docsDir: docs, outDir: out, landing: withLanding ? landingSourcesFor(layoutFor(docs).repoRoot) : undefined });
  if (!result.ok) {
    for (const message of result.diagnostics) stderr(`${message}\n`);
    stderr(`docs build failed: ${result.diagnostics.length} problem(s), no output written\n`);
    return 1;
  }
  stdout(`built ${result.pages.length} pages into ${out}\n`);
  return 0;
}
