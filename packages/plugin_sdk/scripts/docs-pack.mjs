// Entry of `npm run docs:pack`, which is also the package's `prepack` step. It puts the author documentation into
// the SDK package: the built HTML in docs-dist/ (the docs build of `npm run docs:build`) and the Markdown sources
// from docs/plugins/ (at the repository root, only the pages: README.md, STYLE.md, guides/ and reference/) in
// docs-src/. Both folders are build products that git ignores, like dist/. The old folders are removed first, so a
// removed page cannot linger in the package. On success it prints nothing, so `npm pack --json` stays parseable.
// It runs inside the Golpo repository and needs no network.
import { cpSync, existsSync, mkdirSync, rmSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runDocsBuildCli } from '../dist/docs/cli.js';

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
mkdirSync(sources, { recursive: true });
for (const name of ['README.md', 'STYLE.md', 'guides', 'reference']) {
  if (existsSync(join(docs, name))) cpSync(join(docs, name), join(sources, name), { recursive: true });
}
