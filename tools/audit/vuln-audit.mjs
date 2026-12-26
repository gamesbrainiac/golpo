#!/usr/bin/env node
// Usage: node tools/audit/vuln-audit.mjs [--root DIR] [--policy FILE] [--pub-cache DIR] [--gradle-home DIR]
//        [--npm-url URL] [--osv-url URL] [--timeout-ms N]
// Needs the network. Exit 0: asked everything, no high or critical advisory. 1: advisories found.
// 3: could not ask (part of) it: NOT a clean result. 2: bad usage or policy.
// Only package names and versions are sent (see vulns.mjs).
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadPolicy } from './licences.mjs';
import { auditVulnerabilities, renderVulnReport } from './vulns.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const opts = { endpoints: {} };
let root = resolve(here, '../..');
let policyFile = join(here, 'allowed-licences.txt');
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  const value = () => {
    if (i + 1 >= args.length) {
      console.error(`${a} needs a value`);
      process.exit(2);
    }
    return args[++i];
  };
  if (a === '--root') root = resolve(value());
  else if (a === '--policy') policyFile = resolve(value());
  else if (a === '--pub-cache') opts.pubCache = resolve(value());
  else if (a === '--gradle-home') opts.gradleHome = resolve(value());
  else if (a === '--npm-url') opts.endpoints.npm = value();
  else if (a === '--osv-url') opts.endpoints.osv = value();
  else if (a === '--timeout-ms') opts.timeoutMs = Number(value());
  else {
    console.error(`unknown argument ${a}`);
    process.exit(2);
  }
}
let result;
try {
  result = await auditVulnerabilities(root, loadPolicy(policyFile), opts);
} catch (e) {
  console.error(`vulnerability audit could not run: ${e.message}`);
  process.exit(2);
}
const { text, code } = renderVulnReport(result);
console.log(text);
process.exit(code);
