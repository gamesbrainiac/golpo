// Searches the INSIDE of release artefacts for the user name and the paths of this machine (add-open-distribution task 4.6).
// A file name is not enough: a path can sit in a compiled library, a dex file, a plist or a nested archive. So this reads
// every byte of every file of an artefact (a folder is walked; a zip, APK, AAB, IPA or JAR is opened, also when it sits
// inside another one, up to 4 levels) and looks for each needle in the file names, the contents and the unzipped contents.
//
// Needles (needles()): the account's user name EXACTLY as the system spells it, as a WORD (letters or digits on neither
// side, so the application id `me.nafiulis.golpo` is not a hit for `nafiul`, and the author's name "Nafiul Islam" in a
// licence text, capitalised, is not the account), the home folder, and the checkout (the folder the release is started in).
// A hit says what it found: `sample` is the printable text around it (at most 160 characters).
// A symbolic link is never followed; its target text is searched like a file's content. An archive that cannot be read is
// a problem, not a pass.
//
// CLI: node path-scan.mjs [--root REPO] ARTEFACT...    exit 0 nothing found, 1 something found, 2 usage.
import { lstatSync, readFileSync, readdirSync, readlinkSync, realpathSync } from 'node:fs';
import { homedir, userInfo } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readZipBytes } from '../audit/zip.mjs';

const MAX_DEPTH = 4;
const isZip = (buf) => buf.length > 22 && buf[0] === 0x50 && buf[1] === 0x4b && buf[2] === 0x03 && buf[3] === 0x04;
const escapeRe = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** The things that must not be inside: [{ label, test(buf) }]. `names` are extra literal paths (for example the real checkout). */
export function needles({ user = userInfo().username, home = homedir(), roots = [] } = {}) {
  const word = new RegExp(`(?<![A-Za-z0-9])${escapeRe(user)}(?![A-Za-z0-9])`);
  const literals = [...new Set([home, ...roots].filter((p) => typeof p === 'string' && p.length > 3))];
  return [
    { label: `the user name "${user}"`, at: (buf) => word.exec(buf.toString('latin1'))?.index ?? -1 },
    ...literals.map((p) => ({ label: `the path ${p}`, at: (buf) => buf.indexOf(p) })),
  ];
}

/** The printable text around `at` in `buf`, at most 160 characters. */
function sampleAround(buf, at) {
  const printable = (b) => b >= 0x20 && b < 0x7f;
  let start = at;
  while (start > 0 && at - start < 80 && printable(buf[start - 1])) start -= 1;
  let end = at;
  while (end < buf.length && end - at < 80 && printable(buf[end])) end += 1;
  return buf.toString('latin1', start, end);
}

function scanBytes(where, buf, list, depth, found, unreadable) {
  for (const n of list) {
    const at = n.at(buf);
    if (at >= 0) found.push({ where, found: n.label, sample: sampleAround(buf, at) });
  }
  if (!isZip(buf)) return;
  if (depth >= MAX_DEPTH) {
    unreadable.push(`${where}: archives nested deeper than ${MAX_DEPTH} levels`);
    return;
  }
  let entries;
  try {
    entries = readZipBytes(buf);
  } catch (error) {
    unreadable.push(`${where}: not readable as a zip (${error.message})`);
    return;
  }
  for (const [name, read] of entries) {
    for (const n of list) if (n.at(Buffer.from(name, 'utf8')) >= 0) found.push({ where: `${where}!${name}`, found: `${n.label} (in a file name)`, sample: name });
    if (name.endsWith('/')) continue;
    let data;
    try {
      data = read();
    } catch (error) {
      unreadable.push(`${where}!${name}: ${error.message}`);
      continue;
    }
    scanBytes(`${where}!${name}`, data, list, depth + 1, found, unreadable);
  }
}

function scanPath(path, label, list, found, unreadable, counter) {
  const stat = lstatSync(path);
  for (const n of list) if (n.at(Buffer.from(label, 'utf8')) >= 0) found.push({ where: label, found: `${n.label} (in a file name)`, sample: label });
  if (stat.isSymbolicLink()) {
    scanBytes(`${label} (link)`, Buffer.from(readlinkSync(path), 'utf8'), list, MAX_DEPTH, found, unreadable);
    return;
  }
  if (stat.isDirectory()) {
    for (const name of readdirSync(path).sort()) scanPath(join(path, name), `${label}/${name}`, list, found, unreadable, counter);
    return;
  }
  if (!stat.isFile()) return;
  counter.files += 1;
  counter.bytes += stat.size;
  scanBytes(label, readFileSync(path), list, 0, found, unreadable);
}

/**
 * Scans the artefacts (files or folders). Returns { found: [{ where, found }], unreadable: [text], files, bytes };
 * `where` is the artefact name, then `!` and the entry name for what is inside an archive; `sample` the text around the hit.
 */
export function scanArtefacts(paths, list = needles()) {
  const found = [];
  const unreadable = [];
  const counter = { files: 0, bytes: 0 };
  for (const p of paths) scanPath(p, p.split('/').filter(Boolean).at(-1) ?? p, list, found, unreadable, counter);
  return { found, unreadable, ...counter };
}

export function main(argv) {
  const roots = [];
  const paths = [];
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--root') roots.push(resolve(argv[(i += 1)] ?? ''), realpathSync(resolve(argv[i] ?? '')));
    else paths.push(argv[i]);
  }
  if (paths.length === 0) {
    process.stderr.write('usage: path-scan.mjs [--root REPO] ARTEFACT...\n');
    return 2;
  }
  const r = scanArtefacts(paths, needles({ roots }));
  for (const f of r.found) process.stdout.write(`FOUND ${f.found} in ${f.where}: ${JSON.stringify(f.sample)}\n`);
  for (const u of r.unreadable) process.stdout.write(`UNREADABLE ${u}\n`);
  process.stdout.write(`path-scan: ${r.files} files, ${r.bytes} bytes read, ${r.found.length} hits, ${r.unreadable.length} unreadable\n`);
  return r.found.length || r.unreadable.length ? 1 : 0;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = main(process.argv.slice(2));
