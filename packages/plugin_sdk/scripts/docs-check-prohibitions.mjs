// Entry of `npm run check:docs-prohibitions`. It runs the compiled check (dist/docs/, built just before by the
// script) on the repository's docs/plugins folder unless `--docs` names another.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckProhibitionsCli } from '../dist/docs/check-prohibitions.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckProhibitionsCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
