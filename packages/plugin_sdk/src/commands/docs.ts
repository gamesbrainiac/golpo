// `golpo-plugin docs [--sources]` (REF-724).
//
// Prints where the plugin author documentation is on this machine, without network access: the absolute path of the
// entry page of the built HTML (`docs-dist/index.html`), or with `--sources` the folder of the Markdown sources
// (`docs-src/`). Both ship inside the SDK package (the package's `prepack` step builds them), so the command works from an
// installed tarball. In a checkout the docs must be built first (`npm run docs:pack`).
//
// Output (stdout): one absolute path. Failures go to stderr. Exit code: 0 printed, 1 the docs are not in this package
// (not built), 2 usage.
import { existsSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { CommandContext } from '../sign/commands.js';
import { parseArgs } from './args.js';

export const EXIT_DOCS_OK = 0;
export const EXIT_DOCS_MISSING = 1;
export const EXIT_DOCS_USAGE = 2;

/** The package root (src/commands and dist/commands are both two levels down). */
const PACKAGE_ROOT = fileURLToPath(new URL('../../', import.meta.url));
/** Names the built docs and the Markdown sources have in the package. */
export const DOCS_ENTRY = join('docs-dist', 'index.html');
export const DOCS_SOURCES = 'docs-src';

export function docsUsage(): string {
  return [
    'Usage: golpo-plugin docs [--sources]',
    '',
    'Prints the absolute path of the plugin author documentation shipped in this package: the entry page of the built',
    'HTML (open it in a browser). It reads local files only and needs no network.',
    '',
    '  --sources  print the folder of the Markdown sources instead (README.md is the index)',
    '',
    'Exit code: 0 printed, 1 the documentation is not part of this package, 2 usage.',
    '',
  ].join('\n');
}

export function docsCommand(args: readonly string[], { io }: CommandContext): number {
  const parsed = parseArgs(args, { values: [], flags: ['--sources'] });
  if (typeof parsed === 'string') {
    io.err(`${parsed}\n${docsUsage()}`);
    return EXIT_DOCS_USAGE;
  }
  if (parsed.help) {
    io.out(docsUsage());
    return EXIT_DOCS_OK;
  }
  if (parsed.positionals.length > 0) {
    io.err(`docs takes no arguments, got ${parsed.positionals.length}\n${docsUsage()}`);
    return EXIT_DOCS_USAGE;
  }
  const sources = parsed.flags.has('--sources');
  const target = join(PACKAGE_ROOT, sources ? join(DOCS_SOURCES, 'README.md') : DOCS_ENTRY);
  if (!existsSync(target) || !statSync(target).isFile()) {
    io.err(
      `the documentation is not in this package (${target} is missing); in a checkout run \`npm run docs:pack\`\n`,
    );
    return EXIT_DOCS_MISSING;
  }
  io.out(`${sources ? join(PACKAGE_ROOT, DOCS_SOURCES) : target}\n`);
  return EXIT_DOCS_OK;
}
