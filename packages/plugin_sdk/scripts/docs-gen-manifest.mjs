// Entry of `npm run docs:gen:manifest`. It runs the compiled generator (dist/docs/, built just before by the script) on the
// repository's docs/plugins folder unless `--docs` names another; `--check` compares instead of writing.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runDocsGenManifestCli } from '../dist/docs/gen-manifest-cli.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runDocsGenManifestCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
