// Entry of `npm run docs:build`. It runs the compiled docs generator (dist/docs/, built just before by the
// script) on the repository's docs/plugins folder, writing to docs-dist/ in this package unless told otherwise.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runDocsBuildCli } from '../dist/docs/cli.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runDocsBuildCli(process.argv.slice(2), {
  docs: resolve(packageRoot, '../../docs/plugins'),
  out: resolve(packageRoot, 'docs-dist'),
});
