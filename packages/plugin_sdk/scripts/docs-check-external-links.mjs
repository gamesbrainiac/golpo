// Entry of `npm run check:docs-external-links`: lists the external links of docs/plugins, and with --fetch requests them.
// Needs the network with --fetch; it is not part of `npm run check`.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runExternalLinksCli } from '../dist/docs/check-links.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = await runExternalLinksCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins') });
