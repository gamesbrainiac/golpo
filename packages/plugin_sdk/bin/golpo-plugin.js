#!/usr/bin/env node
// Executable entry of the golpo-plugin CLI. It runs the compiled output of src/cli.ts (dist/),
// so `npm run build` must run before this bin works. `npm test` does not need it.
import { run } from '../dist/cli.js';

process.exitCode = run(process.argv.slice(2));
