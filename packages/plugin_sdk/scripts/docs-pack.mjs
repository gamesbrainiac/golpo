// Entry of `npm run docs:pack`, which is also the package's `prepack` step. It puts the author documentation into
// the SDK package: the built HTML in docs-dist/ (the docs build of `npm run docs:build`) and the Markdown sources
// from docs/plugins/ (at the repository root, only the pages of the site) in docs-src/, with every included file written
// into the page: a reader of the package does not have the files that the include directives name. Both folders are build products that git ignores, like dist/. The old folders are removed first, so a
// removed page cannot linger in the package. On success it prints nothing, so `npm pack --json` stays parseable.
// It runs inside the Golpo repository and needs no network.
import { existsSync, rmSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runDocsBuildCli } from '../dist/docs/cli.js';
import { writeExpandedPages } from '../dist/docs/site.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const docs = resolve(packageRoot, '../../docs/plugins');
const dist = join(packageRoot, 'docs-dist');
const sources = join(packageRoot, 'docs-src');

if (!existsSync(join(docs, 'README.md'))) {
  console.error(`docs:pack: no docs at ${docs}; this script runs inside the Golpo repository`);
  process.exit(1);
}
rmSync(dist, { recursive: true, force: true });
rmSync(sources, { recursive: true, force: true });
const code = runDocsBuildCli(['--docs', docs, '--out', dist], { docs, out: dist }, () => {});
if (code !== 0) process.exit(code);
const problems = writeExpandedPages(docs, sources);
if (problems.length > 0) {
  console.error(problems.join('\n'));
  process.exit(1);
}
