// The `notes` and `plan` steps of `make release-prepare` (add-open-distribution task 4.7; design D6).
//
//   notes  runs FIRST, before `verify` and the 16 minute build: a notes file the owner has not approved (missing, a draft,
//          changed after approval) stops the run in a second, not after an hour. It is the check of release-notes.mjs and
//          nothing else (no tool approves anything).
//   plan   runs LAST. It checks the notes again (the file could have changed during the build), reads the build result in
//          build/release/<version>/ and PRINTS the plan summary; then the run ends. It READS files and WRITES NOTHING: it
//          signs, uploads, tags, publishes and touches no repository and no network. The summary names
//            - the version, the commit it was built from and the approved notes,
//            - the assets of the release (the names after signing) and the unsigned outputs with size and SHA-256,
//            - the AltStore source entry this release would add, made by altstore.mjs on the app's base source and validated
//              against the pinned schema (a release candidate is never listed in the source: it says so),
//            - the owner's next steps and the checksum policy.
//
// THE HASHES ARE THOSE OF UNSIGNED OUTPUTS. Signing changes the APKs, so the published SHA256SUMS differs; the summary says
// so plainly. The final SHA256SUMS is computed by `make release-publish` after signing.
//
// THE PLAN CODE is how `make release-publish` (task 4.9) knows that the plan the owner read is still the plan: a short hash of
// the tag, the commit, the build run, the approved notes and every hash in the summary. It is printed and kept nowhere,
// because a file beside the build result could be changed together with it. The owner types it; release-publish computes it
// again from the files. No code: no plan was read. Another code: something changed since. A dry run prints none.
//
// A DRY RUN needs the same approved notes (the spec: a dry run performs every step except signing and publication).
// Text from the notes and from file names is printed through plain(): control characters cannot get through.
import { createHash } from 'node:crypto';
import { closeSync, existsSync, fstatSync, lstatSync, openSync, readFileSync, readSync } from 'node:fs';
import { dirname, isAbsolute, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { AltstoreError, addVersion } from './altstore.mjs';
import { SUMS_NAME, apkNames, ipaName } from './assets.mjs';
import { expectedFiles } from './build-step.mjs';
import { plain } from './no-binaries.mjs';
import { IDENTITY_NAME, parseIdentity } from './provenance.mjs';
import { DEFAULT_DRAFT, NotesError, approvedNotes, readNotes } from './release-notes.mjs';
import { PUBLIC_KEY_NAME } from './release-signature.mjs';
import { validateSource } from './schema/validate.mjs';
import { computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const BASE_SOURCE = join(here, 'altstore', 'base.json');
const GROUPS = ['android-store', 'android-open', 'ios-store', 'ios-open'];

/** The notes file of a run: the option, else build/release/notes-draft.md of the repository. */
export const notesFileOf = (ctx) => (ctx.notesFile ? (isAbsolute(ctx.notesFile) ? ctx.notesFile : resolve(ctx.root, ctx.notesFile)) : join(ctx.root, DEFAULT_DRAFT));

function checkNotes(ctx) {
  try {
    approvedNotes(notesFileOf(ctx));
    return null;
  } catch (error) {
    if (!(error instanceof NotesError)) throw error;
    return `the release notes are not accepted: ${plain(error.message, 600)}`;
  }
}

/** The early step: refuse notes the owner has not approved before anything slow runs. */
export const NOTES_STEP = {
  id: 'notes',
  title: 'check that the release notes are approved and unchanged (before anything slow runs)',
  run(ctx) {
    const problem = checkNotes(ctx);
    if (!problem) ctx.io.write(`  notes: ${plain(notesFileOf(ctx), 200)} is approved and unchanged\n`);
    return problem;
  },
};

function hashFile(path) {
  const hash = createHash('sha256');
  const fd = openSync(path, 'r');
  try {
    const buf = Buffer.alloc(1 << 20);
    for (let n = readSync(fd, buf, 0, buf.length, null); n > 0; n = readSync(fd, buf, 0, buf.length, null)) hash.update(buf.subarray(0, n));
    return { sha256: hash.digest('hex'), bytes: fstatSync(fd).size };
  } finally {
    closeSync(fd);
  }
}

/** [{ group, name, kind: 'file'|'folder', bytes, sha256 }] of the build result, or { problem }. Never follows a link. */
export function readBuildResult(out, name) {
  if (!existsSync(out) || !lstatSync(out).isDirectory()) return { problem: `there is no build result at ${plain(out, 160)}: run \`make release-prepare\` with the build step first` };
  const rows = [];
  const missing = [];
  for (const group of GROUPS) {
    for (const file of expectedFiles(name)[group]) {
      const path = join(out, group, file);
      let stat;
      try {
        stat = lstatSync(path);
      } catch {
        missing.push(`${group}/${file}`);
        continue;
      }
      if (stat.isSymbolicLink()) return { problem: `${plain(`${group}/${file}`, 160)} of the build result is a link, not the built file` };
      if (stat.isDirectory()) rows.push({ group, name: file, kind: 'folder', bytes: null, sha256: null });
      else if (stat.isFile()) rows.push({ group, name: file, kind: 'file', ...hashFile(path) });
      else return { problem: `${plain(`${group}/${file}`, 160)} of the build result is neither a file nor a folder` };
    }
  }
  if (missing.length) return { problem: `the build result lacks ${missing.map((m) => plain(m, 120)).join(', ')}: run the build step again` };
  const identityPath = join(out, IDENTITY_NAME);
  if (!existsSync(identityPath) || !lstatSync(identityPath).isFile()) return { problem: `the build result lacks ${IDENTITY_NAME}: run the build step again` };
  let identity;
  try {
    identity = parseIdentity(readFileSync(identityPath, 'utf8'));
  } catch (error) {
    return { problem: `${IDENTITY_NAME} of the build result is not valid: ${plain(error.problems?.[0] ?? error.message, 200)}` };
  }
  rows.push({ group: '.', name: IDENTITY_NAME, kind: 'file', ...hashFile(identityPath) });
  return { rows, identity };
}

/**
 * The AltStore source this release would make: the app's base source plus this release's entry, validated against the
 * pinned schema. A release candidate is never listed: no entry is made and there is nothing to validate (the base has no
 * versions yet, which the schema allows only once an entry is added).
 * Returns { entry, listed, problem }.
 */
export function previewSource({ name, ipaBytes, notes, date, baseFile = BASE_SOURCE }) {
  let base;
  try {
    base = JSON.parse(readFileSync(baseFile, 'utf8'));
  } catch (error) {
    return { problem: `the base AltStore source ${plain(baseFile, 120)} cannot be read (${plain(error.code ?? error.message, 80)})` };
  }
  if (computeVersion(`v${name}`).prerelease) return { listed: false };
  try {
    const source = addVersion(base, { version: name, size: ipaBytes, date, notes });
    return { listed: true, entry: source.apps[0].versions.find((v) => v.version === name) };
  } catch (error) {
    if (!(error instanceof AltstoreError)) throw error;
    return { problem: `the AltStore source preview is invalid: ${plain(error.message, 500)}` };
  }
}

/** The code of a plan: `1f0c-...`, five groups of four hex digits. `built` is what readBuildResult returned. */
export function planCode({ tag, notesHash, built: { rows, identity } }) {
  const outputs = rows.map((r) => [r.group, r.name, r.sha256 ?? 'a folder, not hashed']);
  const facts = JSON.stringify(['golpo-release-plan 1', tag, identity.tag, identity.commit, identity.run, notesHash, outputs]);
  return createHash('sha256').update(facts).digest('hex').slice(0, 20).match(/.{4}/g).join('-');
}

const utcSeconds = (d) => `${d.toISOString().slice(0, 19)}Z`;

/** The plan step. Options (tests): now, baseFile. */
export function createPlanStep({ now = () => new Date(), baseFile = BASE_SOURCE } = {}) {
  return {
    id: 'plan',
    title: 'check the notes again, print the plan summary and the AltStore source preview (the run ends here)',
    stopped: 'Nothing was signed, uploaded, tagged or published; the build result is left in build/release/<version>/.',
    run(ctx) {
      let version;
      try {
        version = computeVersion(ctx.tag);
      } catch (error) {
        return `the tag gives no version (${plain(error.message, 100)})`;
      }
      const notesFile = notesFileOf(ctx);
      const problem = checkNotes(ctx);
      if (problem) return problem;
      const notes = readNotes(notesFile);
      const out = join(ctx.root, 'build', 'release', version.name);
      const built = readBuildResult(out, version.name);
      if (built.problem) return built.problem;
      const ipa = built.rows.find((r) => r.group === 'ios-open' && r.name === ipaName(version.name));
      const preview = previewSource({ name: version.name, ipaBytes: ipa.bytes, notes: notes.body, date: utcSeconds(now()), baseFile });
      if (preview.problem) return preview.problem;

      const w = (text = '') => ctx.io.write(`${text}\n`);
      const rule = '-'.repeat(72);
      const id = built.identity;
      w(rule);
      w(`PLAN for ${plain(ctx.tag, 40)}${ctx.dryRun ? '  (DRY RUN: it can never be published as it is)' : ''}`);
      w(rule);
      w(`version        ${version.name} (version code ${version.code})${version.prerelease ? ', a PRE-RELEASE: the app will not offer it as an update, the source does not list it' : ''}`);
      w(`built from     commit ${plain(id.commit, 40)} (tag ${plain(id.tag, 40)}), build run ${plain(id.run, 40)}`);
      w(`build result   ${plain(out, 200)}`);
      if (!ctx.dryRun) w(`plan code      ${planCode({ tag: ctx.tag, notesHash: notes.hash, built })}`);
      w('');
      w(`RELEASE NOTES  (${plain(notesFile, 160)}: approved by the owner, text sha256 ${notes.hash})`);
      for (const line of notes.body.replace(/\s+$/, '').split('\n')) w(`  | ${plain(line.replace(/\r$/, ''), 2000)}`);
      w('');
      w('ASSETS OF THE RELEASE  (the names they have after signing)');
      for (const n of apkNames(version.name)) w(`  ${n}`);
      w(`  ${ipaName(version.name)}`);
      w(`  ${SUMS_NAME}, ${SUMS_NAME}.sig, provenance.json, provenance.json.sig, ${PUBLIC_KEY_NAME}  (made by \`make release-publish\`)`);
      w('');
      w('HASHES OF THE UNSIGNED BUILD OUTPUTS');
      w('  These are the outputs of the build BEFORE signing. The Android files are debug-signed placeholders (PLACEHOLDER-DEBUG-SIGNED-...)');
      w('  and the iOS files carry no signature. Signing changes the APKs, so DO NOT compare these hashes with the published ones.');
      for (const r of built.rows) {
        const where = r.group === '.' ? r.name : `${r.group}/${r.name}`;
        w(`  ${r.kind === 'folder' ? '(folder, not hashed)'.padEnd(64) : r.sha256}  ${(r.bytes === null ? '' : `${(r.bytes / 1e6).toFixed(1)} MB`).padStart(9)}  ${plain(where, 200)}`);
      }
      w('');
      w('CHECKSUM POLICY');
      w(`  The final ${SUMS_NAME} is computed by \`make release-publish\` AFTER signing, over the signed assets, and signed too.`);
      w('  Nothing printed above is a checksum of a published file.');
      w('');
      if (preview.listed) {
        w('ALTSTORE SOURCE PREVIEW  (the entry this release would add; valid against the pinned schema)');
        w('  It is made on the app\'s base source, not on the published source.json, which is read only when publishing. The date is the time of this plan and the size is that of the unsigned IPA.');
        for (const line of JSON.stringify(preview.entry, null, 2).split('\n')) w(`  ${plain(line, 2500)}`);
      } else {
        w('ALTSTORE SOURCE PREVIEW');
        w('  A pre-release is never listed in the AltStore source: source.json stays as it is. Nothing is added, so there is nothing to validate.');
      }
      w('');
      w('NEXT STEPS (the owner)');
      if (ctx.dryRun) {
        w('  1. A dry run is only a rehearsal. Read this plan, fix what it shows, tag the commit, then run `make release-prepare TAG=<tag>` without DRY_RUN.');
      } else {
        w('  1. Read this plan: the notes, the asset names, the source entry.');
        w(`  2. Run \`make release-publish TAG=${plain(ctx.tag, 40)}\` with KEYSTORE=<file> and SIGNING_KEY=<file>, and type the tag when it asks. It signs, uploads and publishes.`);
        w(`     It first asks for the plan code of the plan you read. For this plan: ${planCode({ tag: ctx.tag, notesHash: notes.hash, built })}`);
        w('  If anything here is wrong, publish nothing: fix it and run `make release-prepare` again.');
      }
      w('');
      w('release-prepare published, signed, uploaded and tagged nothing, and changed no repository.');
      return null;
    },
  };
}

export const PLAN_STEP = createPlanStep();
