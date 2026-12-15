// Entry of `npm run check:docs-lockstep`: the targets check and (given a base) the lockstep check, on docs/plugins.
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runCheckLockstepCli } from '../dist/docs/check-lockstep.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
process.exitCode = runCheckLockstepCli(process.argv.slice(2), { docs: resolve(packageRoot, '../../docs/plugins'), env: process.env });
