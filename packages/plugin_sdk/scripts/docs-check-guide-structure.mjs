// Entry of `npm run check:docs-guide-structure`. It runs the compiled check (dist/docs/, built just before by the
// script) on the repository's docs/plugins folder unless `--docs` names another.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckGuideStructureCli } from '../dist/docs/check-guide-structure.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckGuideStructureCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
