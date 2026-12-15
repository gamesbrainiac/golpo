// Entry of `npm run lint:docs-style`. It runs the compiled lint (dist/docs/, built just before by the
// script) on the repository's docs/plugins folder unless `--docs` names another.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runLintStyleCli } from '../dist/docs/lint-style.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runLintStyleCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
