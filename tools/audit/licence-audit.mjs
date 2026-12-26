#!/usr/bin/env node
// Usage: node tools/audit/licence-audit.mjs [--root DIR] [--policy FILE] [--pub-cache DIR] [--gradle-home DIR] [--verbose] [--json FILE]
// Exit 0: every dependency has an approved licence. 1: at least one does not (named in the output). 2: bad usage or policy.
import { writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { auditLicences, loadPolicy, renderReport } from './licences.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const opts = { root: resolve(here, '../..'), policy: join(here, 'allowed-licences.txt') };
let verbose = false;
let json = null;
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  const value = () => {
    if (i + 1 >= args.length) {
      console.error(`${a} needs a value`);
      process.exit(2);
    }
    return args[++i];
  };
  if (a === '--root') opts.root = resolve(value());
  else if (a === '--policy') opts.policy = resolve(value());
  else if (a === '--pub-cache') opts.pubCache = resolve(value());
  else if (a === '--gradle-home') opts.gradleHome = resolve(value());
  else if (a === '--json') json = resolve(value());
  else if (a === '--verbose') verbose = true;
  else {
    console.error(`unknown argument ${a}`);
    process.exit(2);
  }
}

let results;
try {
  results = auditLicences(opts.root, loadPolicy(opts.policy), opts);
} catch (e) {
  console.error(`licence audit could not run: ${e.message}`);
  process.exit(2);
}
if (json) writeFileSync(json, JSON.stringify(results, null, 2));
console.log(renderReport(results, { verbose }));
process.exit(results.some((r) => r.status === 'disallowed' || r.status === 'missing') ? 1 : 0);
