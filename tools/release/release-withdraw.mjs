// `make release-withdraw TAG=<tag>` (add-open-distribution task 4.11; design D6, D7). It takes a published release of the
// releases repository back. Start it through release-withdraw.sh; only the owner runs it.
//
//   release-withdraw.sh --tag TAG      (or GOLPO_TAG, which the Makefile sets)
//     --api URL                        for the tests: a fake API on this machine
//   Exit 0 withdrawn (also when it was withdrawn before), 1 refused or failed, 2 usage or no terminal, 130 stopped.
//
// 1. WITHOUT ANY SECRET (owner-run.mjs): it refuses another GitHub account than the owner's, a run without a terminal, a tag that
//    is no version, and an owner who does not type the tag.
// 2. WITH THE TOKEN, the only secret it asks for, read only: whose it is, the repository, and what is there of this version.
// 3. THE WITHDRAWAL, in this order: one commit that takes the version out of altstore/source.json, THEN the release becomes a
//    draft. The other way round AltStore would list a version whose download answers 404 whenever the run ended in between.
//    So while the source lists the version, or nobody can say whether it does, the release is not touched.
// 4. THE LOOK at the end: the source, the release, its files without signing in, and what GitHub calls the latest release.
//
// IT GOES BY WHAT IT SEES, not by what an earlier run did: every step is done only when it is still needed. So a repeat finishes
// a run that stopped anywhere, and changes nothing when all is done. It takes nothing back when it fails, because each state on
// the way is a safe one; the last lines say which one it is, only as far as it was seen.
//
// WHAT IT LEAVES ALONE: checksums/<version>/ (the ledger: a version number is never used twice), the draft and its files, every
// other release (also when GitHub names the wrong one the latest: then it says so), and what is installed on a phone.
// It cannot make a draft of a release that GitHub shows as immutable; only the owner can delete that one, by hand.
import { realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { RELEASES_REPOSITORY, findVersion, leadsTo, serialize, withoutVersion } from './altstore.mjs';
import { plain } from './no-binaries.mjs';
import { accountOfThisMac, checkAccount, checkTerminal, checkTokenOwner, confirmTag, createStop, reason, runOwnerCommand, settled, terminal } from './owner-run.mjs';
import { allowedAssets, newestStable } from './release-structure.mjs';
import { ApiError, addresses, createReleasesApi } from './releases-api.mjs';
import { refuse } from './signing-command.mjs';
import { VersionError, computeVersion } from './version.mjs';

const SOURCE = 'altstore/source.json';
const LEDGER = 'checksums';
const PAGE = `https://github.com/${RELEASES_REPOSITORY}/releases`;
const COMMITS = `https://github.com/${RELEASES_REPOSITORY}/commits`;
const TRIES = 4;

function versionOf(tag) {
  try {
    return computeVersion(tag);
  } catch (error) {
    if (error instanceof VersionError) refuse(plain(error.message, 300));
    throw error;
  }
}

/** The two steps for the owner when the source cannot be changed safely by a program. */
const BY_HAND = (name) => `Do it by hand, in this order: 1. On https://github.com/${RELEASES_REPOSITORY}/blob/HEAD/${SOURCE} press the pencil and take out everything that offers ${name} (or bring the last good file back from ${COMMITS} and take it out of that), then commit. 2. Run this command again: it makes the release a draft and checks everything. If the release must go at once, edit it on ${PAGE} and press "Save draft" first; AltStore may then list ${name} with a download that answers 404 until step 1 is done`;

/** source.json as an object, or null when the file is missing. One that cannot be read stops the run. */
function parsed(text, name) {
  if (text === null) return null;
  let source;
  try {
    source = JSON.parse(text);
  } catch {
    source = null;
  }
  if (!Array.isArray(source?.apps)) refuse(`${SOURCE} of the releases repository is not an AltStore source, so nobody can say what it lists. ${BY_HAND(name)}`);
  return source;
}

const offered = ({ entries, elsewhere }) => entries.length + elsewhere.length > 0;
const isListed = (text, name) => text !== null && offered(findVersion(parsed(text, name), name));

/** The text without its layout: a number that JSON cannot hold, or a name that is there twice, makes a difference. */
const content = (text) => text.replace(/"(?:[^"\\]|\\.)*"|\s+/g, (part) => (part[0] === '"' ? JSON.stringify(JSON.parse(part)) : ''));

/** The new text of source.json without the version, and what was wrong with the file before. It refuses when it cannot be sure. */
function textWithout(text, name) {
  const before = parsed(text, name);
  if (content(text) !== JSON.stringify(before)) refuse(`${SOURCE} holds a name twice or a number that would change when it is written again. ${BY_HAND(name)}`);
  const { source, elsewhere, faults } = withoutVersion(before, name);
  if (elsewhere.length || offered(findVersion(source, name))) refuse(`${SOURCE} offers ${name} at a place that is no entry of a version list: ${plain(elsewhere.join(', '), 300)}. ${BY_HAND(name)}`);
  return { next: serialize(source), faults };
}

/** What GitHub shows now of `tag`, and which release is the latest. */
async function look({ api, branch, tag, version }) {
  const head = await api.head(branch);
  const text = await api.text(SOURCE, head);
  const source = parsed(text, version.name);
  const versions = (source?.apps ?? []).flatMap((app) => (Array.isArray(app?.versions) ? app.versions : [])).map((v) => v?.version);
  const recorded = (await api.folders(LEDGER, head)).includes(version.name);
  const all = await api.releases();
  const of = all.filter((r) => r.tag_name === tag);
  return { source: text !== null, versions, listed: isListed(text, version.name), recorded, all, of, open: of.filter((r) => r.draft !== true), strays: all.filter((r) => r.draft !== true && r.tag_name !== tag && r.assets.some((a) => leadsTo(`/${a.name}`, version))), latest: await api.latest() };
}

const DEAD = (name) => `AltStore LISTS ${name}, AND ITS DOWNLOAD ANSWERS 404`;
const IMMUTABLE = (tag) => `GitHub shows ${tag} as IMMUTABLE, so it cannot be made a draft, and it stays PUBLIC until you delete it: "Immutable releases" was on in the settings of ${RELEASES_REPOSITORY} when it was published. Delete the release on ${PAGE}, switch that setting off, and run this command again, which then checks the rest`;

// ------------------------------------------------------------------------------------------------------------- the two steps

class NotListed extends Error {}

/** One commit without the version. It returns only when the version was seen to be gone from the source. */
async function takeOutOfSource(run) {
  const { api, branch, tag, version, say, stop, wait, done } = run;
  for (let n = 1; ; n++) {
    say(`taking ${version.name} out of ${SOURCE}`);
    try {
      await api.commit({
        branch,
        message: `withdraw: ${tag}`,
        say,
        change: async (head) => {
          const text = await api.text(SOURCE, head);
          if (!isListed(text, version.name)) throw new NotListed();
          const { next, faults } = textWithout(text, version.name);
          if (faults.length) say(`the rest of ${SOURCE} has faults, which this command leaves as they are, and AltStore may not be able to read it: ${plain(faults.join('; '), 600)}`);
          return { [SOURCE]: next };
        },
      });
      done.removed = true;
      return;
    } catch (error) {
      if (error instanceof NotListed) return;
      const now = await api.head(branch).then((head) => api.text(SOURCE, head)).then((text) => isListed(text, version.name)).catch(() => null);
      if (now === false) {
        done.removed = true;
        return;
      }
      done.commit = error.commit;
      done.byHand = !(error instanceof ApiError); // the source itself is in the way: the error says what to do
      // refused, for example because somebody else committed at the same moment: made again from the new state
      if (error.unknown || !(error instanceof ApiError) || n === TRIES) throw error;
    }
    await stop.point();
    await wait(n * 2000);
  }
}

/** Asks for a draft until GitHub shows one. The same request again can only have the same result, however late one is carried out. */
async function makeDraft({ api, tag, say, wait, done }, release) {
  const fixed = () => {
    done.byHand = true;
    refuse(IMMUTABLE(tag));
  };
  let failed = null;
  let asked = false;
  for (let n = 0; ; n++) {
    // read right before every request: a release is changed only while it is seen to be the one of this tag
    let shown = null;
    try {
      shown = await api.release(release.id);
    } catch (error) {
      if (error.status === 404) return; // somebody deleted it meanwhile: the look at the end says what is there
      failed ??= error;
    }
    if (shown && shown.tag_name !== tag) {
      const what = `the release ${Number(release.id)} was ${tag} and is now ${plain(shown.tag_name, 60)}: somebody renamed it during this run`;
      done.byHand = true;
      if (!asked) refuse(`${what}. It was left alone. Look at ${PAGE}`);
      refuse(`${what}, which had asked for a draft already. GitHub shows it as ${shown.draft === true ? 'a DRAFT' : 'public, and that may still change'}. Look at ${PAGE}, and publish it again there if it must be public`);
    }
    if (shown?.draft === true) return;
    if (shown?.immutable === true) fixed();
    if (n === TRIES) throw failed ?? new ApiError(`GitHub still shows ${tag} as published`);
    if (n > 0) await wait(n * 2000);
    if (!shown) continue;
    if (!asked) say(`making the release ${tag} a draft`);
    failed = null;
    asked = true;
    done.changed = true;
    try {
      await api.updateRelease(release.id, { draft: true });
    } catch (error) {
      failed = error;
      done.late ||= error.unknown === true;
    }
  }
}

// ---------------------------------------------------------------------------------------------------------- what is said

/** After a failure: what is there now, as far as GitHub shows it. It never throws. */
async function whatIsLeft(run) {
  const { tag, version: { name }, done } = run;
  const said = [];
  const now = await look(run).catch(() => null);
  if (now === null) said.push(`LOOK AT ${PAGE} AND AT ${SOURCE} IN ${COMMITS} NOW: they could not be read, so it is NOT KNOWN what is left. If the source lists ${name} and the release is a draft or gone, ${DEAD(name)}.`);
  else if (now.listed && now.open.length) said.push(`Nothing is withdrawn: GitHub shows ${tag} as PUBLIC, and ${SOURCE} lists ${name}.`);
  else if (now.listed) said.push(`LOOK AT ${SOURCE} NOW: ${DEAD(name)}, because the release is ${now.of.length ? 'a draft' : 'gone'}. That stays so until the entry is taken out.`);
  else said.push(`${SOURCE} does not list ${name}. ${now.open.length ? `GitHub shows the release ${tag} as PUBLIC: it can be downloaded, and Golpo Open on Android may announce it.` : `GitHub shows ${now.of.length ? `${tag} as a draft, which only you can see` : `no release of ${tag}`}.`}`);
  if (done.commit) said.push(`GitHub did not answer whether the commit "withdraw: ${tag}" (${done.commit.sha.slice(0, 12)}) was made, and it may still be made. Look at ${COMMITS}.`);
  if (done.late && now?.open.length !== 0) said.push(`GitHub did not answer a request to make ${tag} a draft, and may still carry it out. Look at ${PAGE} again after some minutes.`);
  if (!done.byHand) said.push(`Run the same command again: it goes on from what it finds. ${now && !now.open.length ? '' : `If that does not help, edit the release on ${PAGE} and press "Save draft", but only after ${SOURCE} does not list ${name} any more.`}`.trim());
  return said;
}

function whatWasDone({ tag, version: { name, prerelease }, done }, now) {
  const said = [`PASS: ${tag} is withdrawn${done.changed || done.removed ? '' : ' already, and nothing had to be changed'}. ${now.of.length ? 'Its release is a draft, which only you can see' : 'There is no release of it'}; installed copies stay as they are.`];
  said.push(`The latest release is ${now.latest ? plain(now.latest.tag_name, 60) : 'none: Golpo Open on Android announces nothing'}.`);
  said.push(!now.source ? `There is no ${SOURCE}.` : now.versions.length ? `The newest version in ${SOURCE} is ${plain(now.versions[0], 60)}.` : `${SOURCE} lists no version until the next stable release.`);
  if ((done.removed || done.changed) && !prerelease) said.push(`GitHub and AltStore keep a copy of the source for some minutes or longer. A phone with an old copy still shows ${name}, and ITS DOWNLOAD ANSWERS 404 until the phone reads the source again.`);
  if (now.recorded) said.push(`${LEDGER}/${name} stays: the version number is not used again.`);
  else said.push(`${LEDGER}/${name} is not there, so \`make release-publish\` did not finish for this version (or somebody removed it). If that run was today, look at ${PAGE} and ${COMMITS} again after some minutes, because GitHub may still carry out what it did not answer. ${prerelease ? '' : `If it makes the commit "release: ${tag}" now, ${DEAD(name)}: run this command again then, which takes the entry out. `}Take the next version number if anybody could download this one.`);
  return said;
}

// --------------------------------------------------------------------------------------------------------------- the run

/** The whole run; throws when it refuses or fails. For the tests: `io` (the terminal), `account`, `at` (the addresses), `wait`. */
export async function runWithdraw({ tag, stop = createStop(), io = terminal(), account = accountOfThisMac, at = addresses(), wait }) {
  const say = (text) => io.write(`release-withdraw: ${text}\n`);

  // 1. nothing here reads a secret
  checkAccount(await account());
  checkTerminal(io);
  const version = versionOf(tag);
  say(`${tag} will be taken out of the AltStore source, and its release becomes a draft that nobody else can see or download. What is installed stays. Never use the number ${version.name} again`);
  await confirmTag(io, tag, 'withdraw it');
  await stop.point();

  // 2. from here on with the token
  const api = createReleasesApi({ token: await io.askToken(), at, ...(wait ? { wait } : {}) });
  api.signal = stop.signal;
  const run = { api, tag, version, say, stop, wait: wait ?? ((ms) => new Promise((r) => setTimeout(r, ms))), done: {} };
  const { done } = run;
  try {
    say(`looking at ${RELEASES_REPOSITORY}`);
    run.branch = await checkTokenOwner(api);
    const before = await look(run);
    if (!before.of.length && !before.listed && !before.recorded) refuse(`${tag} was never released: there is no release, no entry in ${SOURCE} and no ${LEDGER}/${version.name}. Look at the tag that you typed`);
    if (before.listed && !before.open.length) say(`${DEAD(version.name)} at this moment, because its release is ${before.of.length ? 'a draft' : 'gone'}`);
    await stop.point();

    // 3. a signal does not cut a change off: the run stops between the two steps
    api.signal = null;
    done.started = before.listed || before.open.length > 0;
    if (before.listed) await takeOutOfSource(run);
    await stop.point();
    for (const release of before.open) await makeDraft(run, release);

    // 4. the last look
    say('looking at what everybody sees now');
    let now;
    const left = await settled(async () => {
      now = await look(run);
      const found = [];
      if (now.listed) found.push(now.open.length ? `${SOURCE} lists ${version.name}` : DEAD(version.name));
      if (now.open.length) found.push(`GitHub shows ${tag} as public`);
      for (const r of now.strays) found.push(`the public release ${plain(r.tag_name, 60)} holds files of ${version.name}. This command changes only the release ${tag}: look at it on ${PAGE}`);
      for (const name of allowedAssets(version.name)) {
        const open = await api.isPublic(tag, name).catch((error) => {
          found.push(`it is not known whether ${name} can still be downloaded without signing in (${reason(error)})`);
          return null;
        });
        if (open) found.push(`${name} can still be downloaded without signing in`);
        if (open === null) break;
      }
      const [is, must] = [now.latest?.tag_name ?? 'none', newestStable(now.all)?.tag_name ?? 'none'];
      if (is !== must) found.push(`the latest release is ${plain(is, 60)} and must be ${plain(must, 60)}, the newest stable one${must === 'none' ? '' : `: edit ${plain(must, 60)} on ${PAGE} and tick "Set as the latest release"`}`);
      return found;
    }, run.wait);
    if (left.length) refuse(`the withdrawal is not complete:${left.map((p) => `\n  ${plain(p, 400)}`).join('')}`);
    for (const sentence of whatWasDone(run, now)) say(sentence);
  } catch (error) {
    api.signal = null;
    if (!done.started) say('Nothing was changed on GitHub.');
    else {
      say('FAILED. This is what is there now');
      for (const sentence of await whatIsLeft(run)) say(sentence);
    }
    throw error;
  }
}

const USAGE = 'usage: make release-withdraw TAG=v1.4.0';

/** The options, from the arguments or the variable that the Makefile sets. No value is ever repeated in a message. */
export function parseOptions(argv, env = process.env) {
  const names = { '--tag': 'tag', '--api': 'api' };
  const given = { tag: env.GOLPO_TAG };
  for (let i = 0; i < argv.length; i += 2) {
    if (!Object.hasOwn(names, argv[i])) refuse(`an argument that does not belong here\n${USAGE}`, 2);
    if (!argv[i + 1]) refuse(`${argv[i]} needs a value\n${USAGE}`, 2);
    given[names[argv[i]]] = argv[i + 1];
  }
  if (!given.tag) refuse(`TAG is missing\n${USAGE}`, 2);
  const at = addresses(given.api);
  if (!at) refuse('--api is for a fake API on this machine only', 2);
  return { tag: given.tag, at };
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  process.exitCode = await runOwnerCommand('release-withdraw', (stop) => runWithdraw({ ...parseOptions(process.argv.slice(2)), stop }));
}
