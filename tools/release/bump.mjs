// `make release-bump VERSION=<version>` (add-open-distribution task 4.16): the edit that comes before the owner commits
// and tags a release. It
//   - sets `version: <name>+<code>` in app/pubspec.yaml, both from the version by the rules of version.mjs (the code is
//     major*1_000_000 + minor*10_000 + patch*100 + rc, 99 for a stable version), and
//   - puts the owner-approved notes under a `## <name>` heading at the top of CHANGELOG.md (below a `# ` title line when
//     the file has one; the file is made when it is missing), the heading `check-version` looks for.
// It commits nothing, creates no tag and runs no network request. It refuses notes that are not approved or were changed
// after approval (approvedNotes() of release-notes.mjs), a version that is not v-less `<major>.<minor>.<patch>[-rc.<n>]`,
// a version the changelog has a heading for already, and a pubspec without a `version:` line. Both files are changed or
// neither: a failed second write puts the first back.
//
// The version and the notes file are untrusted text: strict pattern first, argument lists, no shell. The Makefile hands
// them over through GOLPO_BUMP_VERSION and GOLPO_BUMP_NOTES, so no shell sees them.
//
// CLI: node bump.mjs [--version <v>] [--notes <file>] [--root <repo>]; notes default to build/release/notes-draft.md.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { hasChangelogHeading } from './check-version.mjs';
import { DEFAULT_DRAFT, NotesError, approvedNotes } from './release-notes.mjs';
import { VersionError, computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const VERSION_LINE = /^version:[ \t]*['"]?[^\s'"#]+['"]?[ \t]*(#.*)?$/m;

export class BumpError extends Error {}

/** The new pubspec text, or throws BumpError. */
export function bumpedPubspec(text, name, code) {
  if (!VERSION_LINE.test(text)) throw new BumpError('app/pubspec.yaml has no `version:` line to change');
  return text.replace(VERSION_LINE, (_, comment) => `version: ${name}+${code}${comment ? ` ${comment}` : ''}`);
}

/** The new changelog text: the notes under `## <name>` at the top, below a first `# ` title line when there is one. */
export function bumpedChangelog(text, name, notes) {
  if (hasChangelogHeading(text, name)) throw new BumpError(`CHANGELOG.md has a heading for ${name} already`);
  const entry = `## ${name}\n\n${notes.replace(/\r\n/g, '\n').trim()}\n\n`;
  if (text === '') return `# Changelog\n\n${entry}`;
  const title = /^# [^\n]*(?:\n+|$)/.exec(text);
  return title ? `${title[0].replace(/\n*$/, '')}\n\n${entry}${text.slice(title[0].length)}` : `${entry}${text}`;
}

/** Does the whole bump; returns { name, code }. Throws BumpError, NotesError or VersionError with a plain message. */
export function bump({ root, version, notesFile }) {
  if (typeof version !== 'string' || !/^(?:0|[1-9]\d{0,3})\.(?:0|[1-9]\d?)\.(?:0|[1-9]\d?)(?:-rc\.[1-9]\d?)?$/.test(version)) {
    throw new BumpError(`the version ${JSON.stringify(String(version ?? '').replace(/[^\x20-\x7e]/g, '?').slice(0, 40))} is not <major>.<minor>.<patch> or <major>.<minor>.<patch>-rc.<n> (no leading "v"), for example 1.4.0`);
  }
  const { name, code } = computeVersion(`v${version}`);
  const pubspecFile = join(root, 'app', 'pubspec.yaml');
  const changelogFile = join(root, 'CHANGELOG.md');
  if (!existsSync(pubspecFile)) throw new BumpError(`${pubspecFile} does not exist`);
  const notes = approvedNotes(notesFile);
  const oldPubspec = readFileSync(pubspecFile, 'utf8');
  const oldChangelog = existsSync(changelogFile) ? readFileSync(changelogFile, 'utf8') : '';
  const newPubspec = bumpedPubspec(oldPubspec, name, code);
  const newChangelog = bumpedChangelog(oldChangelog, name, notes);
  writeFileSync(pubspecFile, newPubspec);
  try {
    writeFileSync(changelogFile, newChangelog);
  } catch (e) {
    writeFileSync(pubspecFile, oldPubspec);
    throw new BumpError(`CHANGELOG.md could not be written (${e.message}); pubspec.yaml is back as it was`);
  }
  return { name, code };
}

export function main(argv, env = process.env, io = {}) {
  const write = io.write ?? ((t) => process.stdout.write(t));
  const err = io.err ?? ((t) => process.stderr.write(t));
  const opts = { root: join(here, '..', '..') };
  const valued = { '--version': 'version', '--notes': 'notes', '--root': 'root' };
  for (let i = 0; i < argv.length; i += 1) {
    if (!(argv[i] in valued) || i + 1 >= argv.length) { err('release-bump: usage: make release-bump VERSION=1.4.0 [NOTES=<approved notes file>]\n'); return 2; }
    opts[valued[argv[i]]] = argv[(i += 1)];
  }
  const version = opts.version ?? env.GOLPO_BUMP_VERSION;
  if (version === undefined || version === '') { err('release-bump: give VERSION=<version>, for example VERSION=1.4.0\n'); return 2; }
  const root = resolve(opts.root);
  const notesFile = resolve(root, opts.notes ?? env.GOLPO_BUMP_NOTES ?? DEFAULT_DRAFT);
  try {
    const r = bump({ root, version, notesFile });
    write(`release-bump: app/pubspec.yaml is now ${r.name}+${r.code} and CHANGELOG.md starts with "## ${r.name}". Nothing is committed: read the diff, commit it, then tag.\n`);
    return 0;
  } catch (e) {
    if (!(e instanceof BumpError || e instanceof NotesError || e instanceof VersionError)) throw e;
    err(`release-bump: ${e.message}\n`);
    return 1;
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
