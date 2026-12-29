// The pictures of the AltStore source on their way to the releases repository (add-open-distribution task 4.19; design D6).
// `make release-publish` of a stable release commits the pictures that the source names to `altstore/art/` in the SAME commit
// as the source, or finds them there with the same bytes; a pre-release has neither source nor pictures.
//
// - Each picture is read ONCE, from the art folder only (no symbolic link, no name with a path, a size limit), checked to be
//   the picture the source names (a PNG of the size of its role) and kept in memory: the bytes that go into the commit are the
//   bytes that were checked.
// - The placeholder pictures are refused before any secret is read. A placeholder is recognised by its SHA-256 in
//   `altstore/placeholders.sha256` (see PLACEHOLDERS_FILE); the generator that makes placeholders writes that file itself.
import { createHash } from 'node:crypto';
import { closeSync, constants, fstatSync, openSync, readFileSync, readSync, realpathSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { RELEASES_REPOSITORY } from './altstore.mjs';
import { plain } from './no-binaries.mjs';
import { gitBlobSha } from './releases-api.mjs';
import { ART_RULES, pngSize } from './source-check.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const ART_DIR = join(here, 'altstore');
/** One SHA-256 per line (then, after a space, what it is); `#` starts a comment. Every picture with one of these hashes is a placeholder. */
export const PLACEHOLDERS_FILE = join(ART_DIR, 'placeholders.sha256');
/** Where the pictures live in the releases repository. */
export const ART_FOLDER = 'altstore/art';
export const MAX_PICTURE = 8 * 1024 * 1024;
const NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/;
const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex');

/** [{ path, file, role }]: every picture a source names, by the place in the source. */
export function referencedArt(source) {
  const app = source?.apps?.[0];
  const refs = [['$.iconURL', source?.iconURL, 'icon'], ['$.headerURL', source?.headerURL, 'header'], ['$.apps[0].iconURL', app?.iconURL, 'icon']];
  (Array.isArray(app?.screenshotURLs) ? app.screenshotURLs : []).forEach((u, i) => refs.push([`$.apps[0].screenshotURLs[${i}]`, u, 'screenshot']));
  return refs.filter(([, url]) => url !== undefined).map(([path, url, role]) => ({ path, url, role }));
}

/** The place where the source says that the picture is, and where the commit puts it: raw address of the repository, `altstore/art/<file>`. */
const ADDRESS = new RegExp(`^https://raw\\.githubusercontent\\.com/${RELEASES_REPOSITORY.replace('/', '\\/')}/[A-Za-z0-9._-]+/${ART_FOLDER}/([^/?#]+)$`);

/** The hashes of the placeholders: { hashes: Set } or { problem }. A missing or unreadable list is a problem, never "no placeholders". */
export function readPlaceholders(file = PLACEHOLDERS_FILE) {
  let text;
  try {
    text = readFileSync(file, 'utf8');
  } catch {
    return { problem: `the list of placeholder pictures is missing (${plain(file, 200)}); it is part of the repository, so restore it` };
  }
  const hashes = new Set();
  for (const line of text.split('\n')) {
    const entry = line.replace(/#.*/, '').trim();
    if (!entry) continue;
    const [hash] = entry.split(/\s+/);
    if (!/^[0-9a-f]{64}$/.test(hash)) return { problem: `${plain(file, 200)} holds a line that is no SHA-256: ${plain(line, 80)}` };
    hashes.add(hash);
  }
  return { hashes };
}

/** Reads one file of the art folder once: { bytes } or { problem }. No link is followed, and nothing outside the folder is read. */
function readOnce(dir, file) {
  const at = join(dir, file);
  let fd;
  try {
    const folder = realpathSync(dir);
    if (dirname(realpathSync(at)) !== folder) return { problem: 'is not a file of the art folder' };
    fd = openSync(at, constants.O_RDONLY | constants.O_NOFOLLOW);
    const stat = fstatSync(fd);
    if (!stat.isFile()) return { problem: 'is not a regular file' };
    if (stat.size > MAX_PICTURE) return { problem: `is ${stat.size} bytes, more than the ${MAX_PICTURE} that a picture may have` };
    const bytes = Buffer.alloc(stat.size);
    let got = 0;
    while (got < bytes.length) {
      const n = readSync(fd, bytes, got, bytes.length - got, got);
      if (n === 0) return { problem: 'changed while it was read' };
      got += n;
    }
    return { bytes };
  } catch (error) {
    return { problem: error.code === 'ELOOP' ? 'is a symbolic link' : error.code === 'ENOENT' ? 'is not there' : `cannot be read (${error.code ?? error.name})` };
  } finally {
    if (fd !== undefined) closeSync(fd);
  }
}

/**
 * The pictures that `source` names, read once and checked: { pictures: Map file -> { bytes, role, gitSha, sha256 }, problems, placeholders }.
 * `problems` are sentences for everything that is wrong with a picture; `placeholders` the files whose hash is in the list.
 */
export function readPictures({ source, dir = ART_DIR, listFile = PLACEHOLDERS_FILE }) {
  const [pictures, problems, placeholders] = [new Map(), [], []];
  const list = readPlaceholders(listFile);
  if (list.problem) problems.push(list.problem);
  for (const { path, url, role } of referencedArt(source)) {
    const match = typeof url === 'string' ? ADDRESS.exec(url) : null;
    const file = match?.[1];
    if (!file || !NAME.test(file)) {
      problems.push(`${path}: expected an address ${`https://raw.githubusercontent.com/${RELEASES_REPOSITORY}/<branch>/${ART_FOLDER}/<file>`}, found ${plain(String(url), 120)}, so the release would not put the picture there`);
      continue;
    }
    if (pictures.has(file)) {
      if (pictures.get(file).role !== role && (role === 'screenshot' || pictures.get(file).role === 'screenshot')) problems.push(`${path}: ${file} is named as a ${role} and as a ${pictures.get(file).role}`);
      continue;
    }
    const read = readOnce(dir, file);
    if (read.problem) {
      problems.push(`${path}: ${file} ${read.problem} (${plain(dir, 200)})`);
      continue;
    }
    const size = pngSize(read.bytes);
    if (!size) problems.push(`${path}: ${file} is not a PNG picture`);
    else if (!ART_RULES[role].ok(size)) problems.push(`${path}: ${file} must be ${ART_RULES[role].text}, and is ${size.width}x${size.height} px`);
    else {
      const hash = sha256(read.bytes);
      pictures.set(file, { bytes: read.bytes, role, gitSha: gitBlobSha(read.bytes), sha256: hash });
      if (list.hashes?.has(hash)) placeholders.push(file);
    }
  }
  return { pictures, problems, placeholders };
}

/** What the owner has to do about placeholder pictures, as one message. */
export function placeholderMessage(files, { dir = ART_DIR, listFile = PLACEHOLDERS_FILE } = {}) {
  return `${files.join(', ')} ${files.length === 1 ? 'is' : 'are'} still a PLACEHOLDER (a plain brand picture, not a screen of the app), and the source would show ${files.length === 1 ? 'it' : 'them'} to everybody. `
    + `Either replace ${files.length === 1 ? 'it' : 'them'} in ${dir} with real screenshots (see its README.md) or, if the placeholders are what you want shown, delete their lines from ${listFile}. `
    + 'Then commit that and tag the new commit: release-publish publishes only a tagged, clean commit';
}

/** Used by the generator of the placeholders: writes the list of their hashes, so that making placeholders never forgets to list them. */
export function writePlaceholders(files, listFile = PLACEHOLDERS_FILE) {
  const lines = files.map(({ name, bytes }) => `${sha256(bytes)} ${name}`);
  writeFileSync(listFile, `# SHA-256 of every PLACEHOLDER picture of the AltStore source (tools/release/art-publish.mjs). Written by \`make altstore-art\`.\n# release-publish refuses a stable release while the source shows a picture whose hash is here.\n# Replaced a picture with a real one, or decided that a placeholder is fine? Delete its line.\n${lines.join('\n')}\n`);
}
