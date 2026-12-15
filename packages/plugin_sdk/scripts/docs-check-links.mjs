// Entry of `npm run check:docs-links`: the internal link and anchor check on docs/plugins.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckLinksCli } from '../dist/docs/check-links.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckLinksCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
