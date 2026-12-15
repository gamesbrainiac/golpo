// Entry of `npm run check:docs-coverage`. It runs the compiled check (dist/docs/, built just before by the script)
// on the repository's docs/plugins folder unless `--docs` names another.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckCoverageCli } from '../dist/docs/check-coverage.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckCoverageCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
