// Entry of `npm run check:docs-site`: the check over the built docs site (build/docs-site at the repository root).
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckSiteCli } from '../dist/docs/check-site.js';
import { scanText } from './public-text.mjs';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckSiteCli(process.argv.slice(2), {
  docs: resolve(packageRoot, '../../docs/plugins'),
  site: resolve(packageRoot, '../../build/docs-site'),
  scanText: (name, text) => scanText(name, text),
});
