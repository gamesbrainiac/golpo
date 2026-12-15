// Entry of `npm run check:docs-match-types`. It runs the compiled check (dist/docs/, built just before by the script)
// on the README and WALKTHROUGH.md of this package against src/cli.ts and types/host.d.ts.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckMatchTypesCli } from '../dist/docs/match-types.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckMatchTypesCli(packageRoot);
