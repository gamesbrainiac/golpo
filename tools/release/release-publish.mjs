// `make release-publish TAG=<tag>` (add-open-distribution task 4.9; design D5, D6, D7). It signs what `make release-prepare`
// built and publishes it in the releases repository. Start it through release-publish.sh; only the owner runs it.
//
//   release-publish.sh --tag TAG --keystore FILE --signing-key FILE [--alias NAME] [--notes FILE]
//     (or GOLPO_TAG, GOLPO_PUBLISH_KEYSTORE, GOLPO_PUBLISH_SIGNING_KEY, GOLPO_PUBLISH_ALIAS and GOLPO_NOTES, which the
//     Makefile sets, so that no shell reads them. They hold places, never a key or a password.)
//     --api URL, --default-branch REF   for the tests: a fake API on this machine, another branch
//   Exit 0 published, 1 refused or failed, 2 usage or no terminal, 130 stopped.
//
// 1. WITHOUT ANY SECRET (owner-run.mjs has the shared part). It refuses
//    - another GitHub account than the owner's, and a run without a terminal;
//    - a tag that is not the checked-out, clean commit on the default branch;
//    - a missing or changed plan: the notes must be approved and the build result complete, and the PLAN CODE that the owner
//      types from the plan must be the one that these files give now (plan-step.mjs says what is in it);
//    - an owner who does not type the tag.
// 2. WITH THE TOKEN, read only: whose it is, the repository, a release or a higher version that is there already, the source.
// 3. SIGNING, on private copies that were compared with the plan. sign-apk.sh and sign-release.sh ask for their passwords
//    themselves; no password and no key passes through this process. SHA256SUMS is made after the APKs are signed.
// 4. PUBLISHING, in this order: draft, uploads, every asset downloaded again and its hash compared, the structure check on the
//    draft (release-structure.mjs), the attestation seam, publication, the check of the published release, and LAST one single
//    commit with the checksums of the version (the ledger) and, for a stable release, the new entry of altstore/source.json.
//
// WHEN SOMETHING FAILS, or the owner presses ctrl-C: before publication the draft is deleted; after it, the release goes back
// to being a draft. The source is written last and in one commit, so it is unchanged in both cases. When even that cannot be
// done or found out, the last lines say what the owner has to look at. The signed files of a failed run are deleted.
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, statSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { RELEASES_REPOSITORY, addVersion, serialize } from './altstore.mjs';
import { SUMS_NAME, generateChecksums, ipaName, releaseNotes } from './assets.mjs';
import { attest, attestBeforePublish } from './attest.mjs';
import { sha256File, sourceState } from './build-record.mjs';
import { plain } from './no-binaries.mjs';
import { accountOfThisMac, checkAccount, checkTerminal, checkTokenOwner, confirmTag, createStop, reason, runOwnerCommand, startStep, terminal } from './owner-run.mjs';
import { BASE_SOURCE, notesFileOf, planCode, readBuildResult } from './plan-step.mjs';
import { VERIFY_CHECKS } from './prepare.mjs';
import { IDENTITY_NAME, verifyRelease, writeProvenance } from './provenance.mjs';
import { notesProblems, readNotes } from './release-notes.mjs';
import { readPublishedKey, signatureName } from './release-signature.mjs';
import { allowedAssets, asPublished, structureProblems } from './release-structure.mjs';
import { addresses, createReleasesApi } from './releases-api.mjs';
import { checkSecretFile, path, refuse } from './signing-command.mjs';
import { checkSource } from './source-check.mjs';
import { computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const SOURCE = 'altstore/source.json';
const LEDGER = 'checksums';
const PAGE = `https://github.com/${RELEASES_REPOSITORY}/releases`;
const MAX_PAGE = 125_000;
const list = (problems) => problems.map((p) => `\n  ${plain(p, 400)}`).join('');

// ------------------------------------------------------------------------------------------------- 1. without any secret

/** The tag, the commit and the version agree, by the checks of release-prepare. */
async function checkCommit({ root, tag, defaultBranch }) {
  for (const id of ['tag-shape', 'tag-on-default-branch', 'version-match']) {
    const problem = await VERIFY_CHECKS.find((c) => c.id === id).run({ root, tag, defaultBranch, dryRun: false });
    if (problem) refuse(typeof problem === 'string' ? problem : problem.skipped);
  }
  const { clean, changes } = sourceState(root);
  if (!clean) refuse(`the source has uncommitted changes: ${plain(changes.slice(0, 5).join(', '), 300)}`);
}

/** Reads the plan again from the files it was made of and asks for its code. */
async function checkPlan({ io, root, tag, version, notesFile }) {
  const file = notesFileOf({ root, notesFile });
  const [problem] = notesProblems(file);
  if (problem) refuse(`the release notes are not accepted: ${plain(problem, 600)}`);
  const notes = readNotes(file);
  const from = join(root, 'build/release', version.name);
  const built = readBuildResult(from, version.name);
  if (built.problem) refuse(`there is no plan to publish: ${built.problem}`);
  const code = planCode({ tag, notesHash: notes.hash, built });
  const typed = String(await io.ask('Plan code, from the plan of `make release-prepare` that you read: ')).toLowerCase().replace(/[\s-]/g, '');
  if (!typed) refuse('no plan code was typed: run `make release-prepare`, read its plan, and type the code that it shows');
  if (typed !== code.replaceAll('-', '')) refuse(`this is not the plan that you read: the notes, the build or the commit changed since, or the code has a typing mistake. If you typed it right, run \`make release-prepare\` again and read its plan`);
  return { from, notes: notes.body, rows: built.rows };
}

// ------------------------------------------------------------------------------------------- 2. with the token, read only

/** The new text of source.json: `before` with this version, or the app's base source with it when there is none yet. */
function sourceWith(before, { version, bytes, notes, date }) {
  let source;
  try {
    source = JSON.parse(before ?? readFileSync(BASE_SOURCE, 'utf8'));
  } catch {
    refuse(`${SOURCE} of the releases repository is not JSON`);
  }
  return serialize(addVersion(source, { version: version.name, size: bytes, date, notes }));
}

/** What the releases repository holds already must leave room for this version. Returns { branch, before }. */
async function checkRepository({ api, tag, version, plan, date }) {
  const branch = await checkTokenOwner(api);
  const head = await api.head(branch);
  const [releases, latest, ledger] = [await api.releases(), await api.latest(), await api.folders(LEDGER, head)];
  if (ledger.includes(version.name)) refuse(`${tag} was released before (${LEDGER}/${version.name} exists). A version is never released twice, also not after it was withdrawn: take the next one`);
  const same = releases.find((r) => r.tag_name === tag);
  if (same) refuse(same.draft ? `there is a draft of ${tag} already, left by a run that failed. Look at it, delete it on ${PAGE} and start again` : `${tag} is published already`);
  for (const name of [...ledger.map((n) => `v${n}`), ...releases.filter((r) => !r.draft).map((r) => r.tag_name)]) {
    let other;
    try {
      other = computeVersion(name);
    } catch {
      refuse(`the releases repository holds ${plain(name, 60)}, which is no version: put that in order first`);
    }
    if (other.code >= version.code) refuse(`${name} was released already, and ${tag} is not higher: no phone could install it as an update`);
  }
  if (!version.prerelease) sourceWith(await api.text(SOURCE, head), { version, bytes: plan.ipa.bytes, notes: plan.notes, date });
  return { branch, before: { releases, latest } };
}

// ------------------------------------------------------------------------------------------------------------ 3. signing

/** Copies what will be signed and compares every copy with the plan: from here on nobody can exchange a file. */
function copyPlanned({ from, rows }, to) {
  for (const { group, name, sha256 } of rows.filter((r) => ['android-open', 'ios-open', '.'].includes(r.group))) {
    mkdirSync(join(to, group), { recursive: true });
    copyFileSync(join(from, group, name), join(to, group, name));
    if (sha256File(join(to, group, name)) !== sha256) refuse(`${name} changed after the plan was checked`);
  }
}

/** Makes the release folder; returns its assets: [{ name, path, bytes, sha256 }]. */
async function signAll({ root, tag, version, plan, work, sign, say, stop }) {
  const [copies, dir] = [join(work, 'unsigned'), join(work, 'public')];
  copyPlanned(plan, copies);
  const step = async (what, run) => {
    const code = await run();
    await stop.point();
    if (code !== 0) refuse(`${what} failed (its message is above)`, code === 130 ? 130 : 1);
  };
  say('signing the four APKs');
  await step('signing the APKs', () => sign.apks({ tag, input: join(copies, 'android-open'), out: dir }));
  copyFileSync(join(copies, 'ios-open', ipaName(version.name)), join(dir, ipaName(version.name)));
  writeProvenance({ dir, tag, root, identityFile: join(copies, IDENTITY_NAME) });
  generateChecksums({ dir, version: version.name, root });
  await stop.point();
  say(`signing ${SUMS_NAME} and the provenance`);
  await step(`signing ${SUMS_NAME}`, () => sign.release({ tag, dir }));

  const names = readdirSync(dir).sort();
  const wanted = [...allowedAssets(version.name)].sort();
  if (names.join() !== wanted.join()) refuse(`the release folder does not hold exactly the files of a release: ${plain(names.join(', '), 600)}`);
  const assets = names.map((name) => ({ name, path: join(dir, name), bytes: statSync(join(dir, name)).size, sha256: sha256File(join(dir, name)) }));
  const { problems } = verifyRelease({ dir, tag, publicKeyText: readPublishedKey(root).text });
  if (problems.length) refuse(`the signed release does not verify:${list(problems)}`);
  return assets;
}

// --------------------------------------------------------------------------------------------------------- 4. publishing

/** Asks `check` again for a while, because GitHub shows a change a little later. Returns the problems that stay. */
async function settled(check, wait) {
  for (let n = 1; ; n++) {
    let problems;
    try {
      problems = await check();
    } catch (error) {
      problems = [reason(error)];
    }
    if (problems.length === 0 || n === 6) return problems;
    await wait(n * 1500);
  }
}

/** Problems that were on the releases page before this run are named, but only new ones stop it. */
const newProblems = (now, before) => {
  const old = new Set(structureProblems({ all: before.releases, latest: before.latest, allowDrafts: true }));
  return structureProblems({ ...now, allowDrafts: true }).filter((p) => !old.has(p));
};

/** `done` is what undo() has to know: { create, id, live, commitUnknown }. */
async function publish({ api, tag, version, page, plan, assets, branch, before, date, hook, say, stop, wait, done }) {
  say(`creating the draft of ${tag}`);
  done.create = true;
  const { id } = await api.createDraft({ tag_name: tag, name: `Golpo ${version.name}`, body: page, prerelease: version.prerelease });
  done.id = id;
  for (const asset of assets) {
    await stop.point();
    say(`uploading ${asset.name} (${(asset.bytes / 1e6).toFixed(1)} MB)`);
    await api.upload(id, asset);
  }

  say('downloading every asset again and comparing its hash');
  const draft = await api.release(id);
  if (draft.draft !== true || draft.tag_name !== tag || draft.prerelease !== version.prerelease) refuse(`the draft on GitHub is not the one that was asked for`);
  const there = draft.assets.map((a) => a.name).sort();
  if (there.join() !== assets.map((a) => a.name).sort().join()) refuse(`the draft does not hold exactly the files of the release: ${plain(there.join(', '), 600)}`);
  for (const { id: assetId, name } of draft.assets) {
    await stop.point();
    const { sha256, bytes } = assets.find((a) => a.name === name);
    const got = await api.downloadHash(assetId);
    if (got.sha256 !== sha256 || got.bytes !== bytes) refuse(`${name}: what GitHub gives back is not what was uploaded (SHA-256 ${got.sha256}, not ${sha256})`);
  }
  const shown = asPublished(draft);
  const problems = newProblems({ all: [...before.releases, shown], latest: version.prerelease ? before.latest : shown }, before);
  if (problems.length) refuse(`updaters could not work with this release:${list(problems)}`);
  await stop.point();

  // from here on a signal does not cut a request off: the run looks for it between two steps
  api.signal = null;
  const publishDraft = async () => {
    say('publishing');
    done.live = true;
    try {
      await api.updateRelease(id, { draft: false, prerelease: version.prerelease, make_latest: version.prerelease ? 'false' : 'true' });
    } catch (error) {
      // published or not? Only GitHub knows. When it does not say, undo() takes it for published
      const now = error.unknown ? await api.release(id).catch(() => null) : { draft: true };
      if (now?.draft === true) done.live = false;
      if (now?.draft !== false) throw error;
    }
  };
  await attestBeforePublish({ assets: assets.map((a) => a.name), api: { publishDraft }, hook });
  await stop.point();

  say('looking at the published release as everybody sees it');
  const left = await settled(async () => {
    const found = newProblems({ all: await api.releases(), latest: await api.latest() }, before);
    for (const { name } of assets) if (!(await api.isPublic(tag, name))) found.push(`${name} cannot be downloaded without signing in`);
    return found;
  }, wait);
  if (left.length) refuse(`the published release is not as it must be:${list(left)}`);
  await stop.point();

  say(version.prerelease ? 'recording the checksums in one commit (a pre-release is never listed in the AltStore source)' : 'recording the checksums and listing the version in the AltStore source, in one commit');
  const textOf = (name) => readFileSync(assets.find((a) => a.name === name).path, 'utf8');
  try {
    await api.commit({
      branch,
      message: `release: ${tag}`,
      change: async (head) => {
        if ((await api.folders(LEDGER, head)).includes(version.name)) refuse(`${LEDGER}/${version.name} appeared during the run`);
        const files = Object.fromEntries([SUMS_NAME, signatureName(SUMS_NAME)].map((name) => [`${LEDGER}/${version.name}/${name}`, textOf(name)]));
        if (!version.prerelease) files[SOURCE] = sourceWith(await api.text(SOURCE, head), { version, bytes: plan.ipa.bytes, notes: plan.notes, date });
        return files;
      },
    });
  } catch (error) {
    done.commitUnknown = error.unknown === true;
    throw error;
  }
}

/** Takes back what publish() did. Returns the sentences that say what is left; it never throws. */
async function undo({ api, tag, wait, done }) {
  if (!done.create) return ['Nothing was changed on GitHub.'];
  api.signal = null;
  const attempts = async (change) => {
    for (let n = 1; ; n++) {
      try {
        return await change();
      } catch (error) {
        if (n === 4) return error;
        await wait(n * 2000);
      }
    }
  };
  if (done.live) {
    const failed = await attempts(async () => {
      await api.updateRelease(done.id, { draft: true });
      if ((await api.release(done.id)).draft !== true) throw new Error('still published');
    });
    const said = failed
      ? [`LOOK AT ${PAGE} NOW: ${tag} may be PUBLIC, and it could not be made a draft again (${reason(failed)}). Edit it there and press "Save draft", or delete it.`]
      : [`${tag} is a draft again, and nobody can download it. Delete that draft on ${PAGE} before you publish this version again.`];
    said.push(done.commitUnknown ? `It could not be found out whether ${SOURCE} and ${LEDGER}/ changed. Look at the last commit of ${RELEASES_REPOSITORY}: if it is "release: ${tag}", revert it.` : `${SOURCE} and ${LEDGER}/ are unchanged.`);
    return said;
  }
  const failed = await attempts(async () => {
    // without an id the answer to the creation was lost. There was no release of this tag before the run, so each is ours
    const ids = done.id === undefined ? (await api.releases()).filter((r) => r.tag_name === tag && r.draft).map((r) => r.id) : [done.id];
    for (const id of ids) await api.deleteRelease(id).catch((e) => (e.status === 404 ? null : Promise.reject(e)));
  });
  return [failed ? `A draft of ${tag} may be left (${reason(failed)}). Nobody but you can see it: delete it on ${PAGE}.` : 'No draft is left. Nothing was published, and the source is unchanged.'];
}

// --------------------------------------------------------------------------------------------------------------- the run

/** The signing commands of this repository, each at this terminal. */
const signers = ({ keystore, alias, signingKey, stop }) => ({
  apks: ({ tag, input, out }) => startStep(stop, join(here, 'sign-apk.sh'), [tag, '--keystore', keystore, ...(alias ? ['--alias', alias] : []), '--in', input, '--out', out]),
  release: ({ tag, dir }) => startStep(stop, join(here, 'sign-release.sh'), [tag, '--dir', dir, '--key', signingKey]),
});

/**
 * The whole run; throws when it refuses or fails, after it undid what it did. For the tests: `io` (the terminal), `account`,
 * `sign`, `hook` (the attestation), `at` (the addresses), `now` and `wait`.
 */
export async function runPublish({
  root = resolve(here, '../..'), tag, keystore, signingKey, alias, notesFile, defaultBranch = 'origin/main', stop = createStop(),
  io = terminal(), account = accountOfThisMac, sign, hook = attest, at = addresses(), now = () => new Date(), wait,
}) {
  const say = (text) => io.write(`release-publish: ${text}\n`);

  // 1. nothing here reads a secret
  checkAccount(await account());
  checkTerminal(io);
  await checkCommit({ root, tag, defaultBranch });
  const version = computeVersion(tag);
  const plan = await checkPlan({ io, root, tag, version, notesFile });
  plan.ipa = plan.rows.find((r) => r.group === 'ios-open' && r.name === ipaName(version.name));
  const key = readPublishedKey(root);
  if (key.problem) refuse(key.problem);
  const page = releaseNotes({ version: version.name, approved: plan.notes, root });
  if (page.length > MAX_PAGE) refuse(`the release page has ${page.length} characters, and GitHub takes ${MAX_PAGE}`);
  const [work, kept] = [join(plan.from, 'publishing'), join(plan.from, 'public')];
  for (const dir of [work, kept]) if (existsSync(dir)) refuse(`${dir} exists: an earlier run signed files there. When ${tag} is not on ${PAGE}, delete that folder and start again`);
  io.write(`\n${page.split('\n').map((l) => `  | ${plain(l, 2000)}`).join('\n')}\n\n`);
  say(`this page and ${allowedAssets(version.name).length} files will be PUBLIC in ${RELEASES_REPOSITORY}, as ${version.prerelease ? 'a pre-release (no phone is told about it)' : 'the latest release (every Golpo Open is told about it)'}`);
  await confirmTag(io, tag, 'publish it');
  for (const [file, what] of [[keystore, 'keystore'], [signingKey, 'key file']]) checkSecretFile(file, what);
  await stop.point();

  // 2. from here on with the token
  const api = createReleasesApi({ token: await io.askToken(), at, ...(wait ? { wait } : {}) });
  api.signal = stop.signal;
  const pause = wait ?? ((ms) => new Promise((r) => setTimeout(r, ms)));
  const date = `${now().toISOString().slice(0, 19)}Z`;
  const done = {};
  mkdirSync(work, { mode: 0o700 });
  try {
    say(`looking at ${RELEASES_REPOSITORY}`);
    const { branch, before } = await checkRepository({ api, tag, version, plan, date });
    await stop.point();
    const assets = await signAll({ root, tag, version, plan, work, sign: sign ?? signers({ keystore, alias, signingKey, stop }), say, stop });
    if (!version.prerelease) {
      const source = JSON.parse(sourceWith(await api.text(SOURCE, await api.head(branch)), { version, bytes: plan.ipa.bytes, notes: plan.notes, date }));
      const { fail } = checkSource({ source, assetsDir: join(work, 'public'), version: version.name });
      if (fail.length) refuse(`the AltStore source would not be right:${list(fail)}`);
    }
    await publish({ api, tag, version, page, plan, assets, branch, before, date, hook, say, stop, wait: pause, done });
    done.finished = true;
    say(`PASS: ${tag} is public: ${PAGE}/tag/${tag}`);
    for (const a of assets) io.write(`  ${a.sha256}  ${a.name}\n`);
    renameSync(join(work, 'public'), kept);
    say(`the signed files are in ${kept}`);
  } catch (error) {
    if (done.finished) return say(`the signed files could not be kept (${reason(error)}); the release is complete`);
    say('FAILED, taking back what was done');
    for (const sentence of await undo({ api, tag, wait: pause, done })) say(sentence);
    throw error;
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return undefined;
}

const USAGE = 'usage: make release-publish TAG=v1.4.0 KEYSTORE=<file> SIGNING_KEY=<file> [NOTES=<approved notes file>]';

/** The options, from the arguments or the variables that the Makefile sets. No value is ever repeated in a message. */
export function parseOptions(argv, env = process.env) {
  const names = { '--tag': 'tag', '--keystore': 'keystore', '--signing-key': 'signingKey', '--alias': 'alias', '--notes': 'notesFile', '--api': 'api', '--default-branch': 'defaultBranch' };
  const given = { tag: env.GOLPO_TAG, keystore: env.GOLPO_PUBLISH_KEYSTORE, signingKey: env.GOLPO_PUBLISH_SIGNING_KEY, alias: env.GOLPO_PUBLISH_ALIAS, notesFile: env.GOLPO_NOTES };
  for (let i = 0; i < argv.length; i += 2) {
    if (!Object.hasOwn(names, argv[i])) refuse(`an argument that does not belong here\n${USAGE}`, 2);
    if (!argv[i + 1]) refuse(`${argv[i]} needs a value\n${USAGE}`, 2);
    given[names[argv[i]]] = argv[i + 1];
  }
  const opts = Object.fromEntries(Object.entries(given).filter(([, v]) => v));
  for (const [name, word] of [['tag', 'TAG'], ['keystore', 'KEYSTORE'], ['signingKey', 'SIGNING_KEY']]) if (!opts[name]) refuse(`${word} is missing\n${USAGE}`, 2);
  opts.at = addresses(opts.api);
  if (!opts.at) refuse('--api is for a fake API on this machine only', 2);
  for (const name of ['keystore', 'signingKey']) opts[name] = path(opts[name]);
  return opts;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  process.exitCode = await runOwnerCommand('release-publish', (stop) => runPublish({ ...parseOptions(process.argv.slice(2)), stop }));
}
