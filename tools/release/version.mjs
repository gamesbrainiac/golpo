// Version name and version code from a release tag (add-open-distribution design D2).
//
// Tag format: v<major>.<minor>.<patch> or v<major>.<minor>.<patch>-rc.<n>; nothing else is accepted
// (no spaces, no leading zeros, no other pre-release label, no build metadata).
// Version name: the tag without its `v` (1.4.0, 1.5.0-rc.1).
// Version code: major*1_000_000 + minor*10_000 + patch*100 + rc, where rc is 99 for a stable tag and
// n (1..98) for -rc.n, so a release candidate sorts below its stable release. minor and patch are 0..99.
// The code never exceeds Android's limit of 2_100_000_000. One code for both flavours and every APK
// (no per-ABI offset).
//
// CLI: node version.mjs <tag> [--ledger <checksums dir>] [--name | --code | --json]
//   Prints `<name> <code>` (or just one field / JSON). With --ledger, the code must be greater than the
//   code of every `<version>/` directory in the ledger (withdrawn versions stay in it).
//   Exit 0 on success; exit 1 with one line `version: <reason>` on stderr otherwise; exit 2 on bad usage.
import { existsSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const MAX_VERSION_CODE = 2_100_000_000;
const STABLE_RC = 99;

const TAG = /^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-rc\.(0|[1-9]\d*))?$/;

export class VersionError extends Error {}

function fail(message) {
  throw new VersionError(message);
}

function parse(text, what, withV) {
  if (typeof text !== 'string' || text === '') fail(`${what} is empty`);
  if (/\s/.test(text)) fail(`${what} ${JSON.stringify(text)} contains whitespace`);
  const source = withV ? text : `v${text}`;
  if (withV && !text.startsWith('v')) fail(`${what} ${JSON.stringify(text)} must start with "v"`);
  if (!withV && text.startsWith('v')) fail(`${what} ${JSON.stringify(text)} must not start with "v"`);
  const m = TAG.exec(source);
  if (!m) {
    fail(`${what} ${JSON.stringify(text)} is not v<major>.<minor>.<patch> or v<major>.<minor>.<patch>-rc.<n> (no leading zeros, no other suffix)`);
  }
  const [major, minor, patch] = [m[1], m[2], m[3]].map(Number);
  const rc = m[4] === undefined ? null : Number(m[4]);
  if (minor > 99) fail(`${what} ${JSON.stringify(text)}: minor ${minor} is above 99`);
  if (patch > 99) fail(`${what} ${JSON.stringify(text)}: patch ${patch} is above 99`);
  if (rc !== null && (rc < 1 || rc > 98)) fail(`${what} ${JSON.stringify(text)}: rc number ${rc} is outside 1..98`);
  if (m[1].length > 4) fail(`${what} ${JSON.stringify(text)}: version code exceeds ${MAX_VERSION_CODE}`);
  const code = major * 1_000_000 + minor * 10_000 + patch * 100 + (rc ?? STABLE_RC);
  if (code > MAX_VERSION_CODE) fail(`${what} ${JSON.stringify(text)}: version code ${code} exceeds ${MAX_VERSION_CODE}`);
  return { name: source.slice(1), code, prerelease: rc !== null };
}

/** Parse a tag (`v1.4.0`, `v1.5.0-rc.1`) into { name, code, prerelease }; throws VersionError. */
export function computeVersion(tag) {
  return parse(tag, 'tag', true);
}

/** Highest code recorded in a `checksums/` ledger directory (0 when empty); throws VersionError. */
export function highestLedgerCode(ledgerDir) {
  if (!existsSync(ledgerDir) || !statSync(ledgerDir).isDirectory()) fail(`ledger ${ledgerDir} is not a directory`);
  let highest = 0;
  for (const entry of readdirSync(ledgerDir, { withFileTypes: true })) {
    if (!entry.isDirectory() || entry.name.startsWith('.')) continue;
    highest = Math.max(highest, parse(entry.name, 'ledger entry', false).code);
  }
  return highest;
}

/** computeVersion plus the ledger rule: the code must be greater than every code ever released. */
export function computeReleaseVersion(tag, { ledgerDir } = {}) {
  const v = computeVersion(tag);
  if (ledgerDir !== undefined) {
    const highest = highestLedgerCode(ledgerDir);
    if (v.code <= highest) fail(`version code ${v.code} of ${tag} is not greater than the highest released code ${highest}`);
  }
  return v;
}

function main(argv) {
  const positional = [];
  let ledgerDir;
  let format = 'text';
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--ledger') ledgerDir = argv[++i];
    else if (a === '--name' || a === '--code' || a === '--json') format = a.slice(2);
    else if (a.startsWith('--')) return usage(`unknown option ${a}`);
    else positional.push(a);
  }
  if (positional.length !== 1 || (ledgerDir === undefined && argv.includes('--ledger'))) return usage('expected exactly one tag');
  try {
    const v = computeReleaseVersion(positional[0], { ledgerDir });
    const out = { text: `${v.name} ${v.code}`, name: v.name, code: String(v.code), json: JSON.stringify(v) }[format];
    process.stdout.write(`${out}\n`);
    return 0;
  } catch (e) {
    if (!(e instanceof VersionError)) throw e;
    process.stderr.write(`version: ${e.message}\n`);
    return 1;
  }
}

function usage(reason) {
  process.stderr.write(`version: ${reason}; usage: version.mjs <tag> [--ledger <dir>] [--name|--code|--json]\n`);
  return 2;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
