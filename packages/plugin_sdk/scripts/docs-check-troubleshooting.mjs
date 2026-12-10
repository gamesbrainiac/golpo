// Entry of `npm run check:docs-troubleshooting`. It runs the compiled check (dist/docs/, built just before by the
// script) on the repository's docs/plugins folder unless `--docs` names another.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckTroubleshootingCli } from '../dist/docs/check-troubleshooting.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckTroubleshootingCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
