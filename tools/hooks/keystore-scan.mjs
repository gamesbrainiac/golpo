// The keystore half of the secret scan (add-open-distribution task 2.7, design D5): no file that holds a signing key may
// enter the repository, whatever it is called. Started by tools/hooks/secret-scan.sh, beside gitleaks, because gitleaks
// skips binary files completely (even its own rule for the name *.p12 never fires in git mode). A keystore written as
// base64 text is gitleaks' part: the rule `keystore-base64` in .gitleaks.toml.
//
//   node tools/hooks/keystore-scan.mjs --staged             what the next commit would add
//   node tools/hooks/keystore-scan.mjs --range A..B         every version of every file those commits add or change
//   node tools/hooks/keystore-scan.mjs --all                the same for all branches and tags
//
// Refused by NAME: *.p12, *.pfx, *.jks, *.jceks, *.bks, *.keystore. Refused by CONTENT under any name: PKCS12, JKS and
// JCEKS. Not found: a keystore inside an archive or an encrypted file, or with bytes put before it.
//
// Exit: 0 nothing found; 99 found, one line `<path>  (<what>)` each on standard output, with the commit unless staged;
// 1 the scan could not run. Nothing of a file's content is ever printed.
import { spawnSync } from 'node:child_process';
import { realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

/** Keystores that may be in the repository: exact paths of invented, TEST ONLY fixtures. None exists; tests make theirs at run time. */
export const ALLOWED = [];

const KEYSTORE_NAME = /\.(p12|pfx|jks|jceks|bks|keystore)$/i;
const PKCS7_OID = Buffer.from('06092a864886f70d0107', 'hex'); // contentType of a PKCS12 file: 1.2.840.113549.1.7.x
const CHUNK = 64 * 1024 * 1024;

/** The offset after a DER/BER tag and its length, or -1 when the tag is another. */
function enter(buf, at, tag) {
  if (at < 0 || buf[at] !== tag || at + 1 >= buf.length) return -1;
  const first = buf[at + 1];
  return at + 2 + (first > 0x80 ? first & 0x7f : 0); // short form and 0x80 (no length given) have no more bytes
}

/** What kind of keystore the bytes are, or null. */
export function keystoreKind(buf) {
  if (buf.length < 8) return null;
  const magic = buf.readUInt32BE(0);
  if ((magic === 0xfeedfeed || magic === 0xcececece) && [1, 2].includes(buf.readUInt32BE(4))) return magic === 0xfeedfeed ? 'JKS' : 'JCEKS';
  // PFX ::= SEQUENCE { version INTEGER 3, authSafe SEQUENCE { contentType OID pkcs7..., ... } ... }
  const version = enter(buf, 0, 0x30);
  if (version < 0 || !buf.subarray(version, version + 3).equals(Buffer.from([2, 1, 3]))) return null;
  const oid = enter(buf, version + 3, 0x30);
  return oid > 0 && buf.subarray(oid, oid + PKCS7_OID.length).equals(PKCS7_OID) ? 'PKCS12' : null;
}

/** The reason a file is refused, or null. */
export function judge(path, content, allowed = ALLOWED) {
  if (allowed.includes(path)) return null;
  const kind = keystoreKind(content);
  if (kind) return `keystore, by its content: ${kind}`;
  return KEYSTORE_NAME.test(path) ? 'keystore, by its name' : null;
}

function git(args, input) {
  const r = spawnSync('git', ['-c', 'log.showRoot=true', ...args], { input, maxBuffer: 1024 * 1024 * 1024 });
  if (r.error || r.status !== 0) throw new Error(`git ${args[0]} failed: ${(r.error?.message ?? r.stderr.toString()).trim().split('\n')[0]}`);
  return r.stdout;
}

/** `--raw -z` output, with `commit:<sha>` headers in a log: [{ sha, path, commit }]. */
export function parseRaw(text) {
  const files = [];
  let commit = null;
  const parts = text.split('\0');
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i].replace(/^\n+/, '');
    if (part.startsWith('commit:')) commit = part.slice(7).trim();
    else if (part.startsWith(':')) {
      const [, mode, , sha] = part.slice(1).split(' ');
      const path = parts[++i];
      if (mode !== '160000') files.push({ sha, path, commit }); // (160000 is a submodule: no file)
    }
  }
  return files;
}

const RAW = ['--raw', '-z', '--no-abbrev', '--no-renames', '--no-ext-diff', '--diff-filter=AMT'];

/** Every file the mode covers, each version and path once. */
function filesOf(mode, range) {
  // -m: a merge is compared with each parent, so what only the merge itself added is seen as well
  const out = mode === '--staged' ? git(['diff', '--cached', ...RAW]) : git(['log', '-m', '--format=commit:%H', ...RAW, mode === '--all' ? '--all' : range, '--']);
  const seen = new Map();
  for (const f of parseRaw(out.toString())) seen.set(`${f.sha} ${f.path}`, f); // git log is newest first: the oldest commit stays
  return [...seen.values()];
}

/** Calls `each(sha, content)` for every blob, a bounded amount in memory at a time. */
function readBlobs(shas, each) {
  if (!shas.length) return;
  const sizes = git(['cat-file', '--batch-check=%(objecttype) %(objectsize)'], `${shas.join('\n')}\n`).toString().trim().split('\n');
  let group = [];
  let total = 0;
  const flush = () => {
    if (!group.length) return;
    const out = git(['cat-file', '--batch'], `${group.join('\n')}\n`);
    let at = 0;
    for (const sha of group) {
      const end = out.indexOf(0x0a, at);
      const size = Number(out.subarray(at, end).toString().split(' ')[2]);
      if (!Number.isInteger(size)) throw new Error(`git cat-file gave no content for ${sha}`);
      each(sha, out.subarray(end + 1, end + 1 + size));
      at = end + 1 + size + 1;
    }
    group = [];
    total = 0;
  };
  shas.forEach((sha, i) => {
    const [type, size] = sizes[i].split(' ');
    if (type !== 'blob') throw new Error(`${sha} is not a file in this repository`);
    if (total + Number(size) > CHUNK) flush();
    group.push(sha);
    total += Number(size);
  });
  flush();
}

export function scan(mode, range) {
  const files = filesOf(mode, range);
  const bySha = Map.groupBy ? Map.groupBy(files, (f) => f.sha) : files.reduce((m, f) => m.set(f.sha, [...(m.get(f.sha) ?? []), f]), new Map());
  const found = [];
  readBlobs([...bySha.keys()], (sha, content) => {
    for (const f of bySha.get(sha)) {
      const why = judge(f.path, content);
      if (why) found.push({ ...f, why });
    }
  });
  return found.sort((a, b) => a.path.localeCompare(b.path));
}

function main([mode, range, ...rest]) {
  if (rest.length || !(mode === '--range' ? /^[^-].*\.\./.test(range ?? '') : ['--staged', '--all'].includes(mode) && range === undefined)) {
    process.stderr.write('usage: keystore-scan.mjs --staged | --range A..B | --all\n');
    return 1;
  }
  try {
    const found = scan(mode, range);
    // a path is printed as JSON when it holds anything unusual, so it cannot forge a line or move the cursor
    for (const f of found) process.stdout.write(`  ${/^[\x20-\x7e]+$/.test(f.path) ? f.path : JSON.stringify(f.path)}  (${f.why}${f.commit ? `; commit ${f.commit.slice(0, 10)}` : ''})\n`);
    return found.length ? 99 : 0;
  } catch (e) {
    process.stderr.write(`${e.message}\n`);
    return 1;
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = main(process.argv.slice(2));
