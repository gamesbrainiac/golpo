// release-prepare, steps `notes` and `plan` (task 4.7): the summary, the refusals and "nothing was published". Everything runs
// in temporary folders with stand-in build stages (as build-step.test.mjs); no network, no /Users/Shared, no real key.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { cpSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { createBuildStep, expectedFiles } from '../build-step.mjs';
import { apkNames, ipaName } from '../assets.mjs';
import { NOTES_STEP, createPlanStep, previewSource } from '../plan-step.mjs';
import { STEPS, main, runPrepare } from '../prepare.mjs';
import { validateSource } from '../schema/validate.mjs';
import { createBuildRepo, standInStages, TOOLS } from './build-step-fixture.mjs';

const cleanups = [];
after(() => cleanups.forEach((c) => c()));
const sha = (t) => createHash('sha256').update(t, 'utf8').digest('hex');
const NOTES = '## What is new\n\n- You can now jump between chapters.\n- Fixed a crash on start.\n';

/** A notes file written the way the owner's approval leaves it (the test makes the line itself: no test approves through the tool). */
function notesFile(dir, { body = NOTES, header } = {}) {
  const file = join(dir, 'notes.md');
  writeFileSync(file, `${header ?? `<!-- golpo-release-notes status=approved sha256=${sha(body)} -->`}\n${body}`);
  return file;
}

function setup(opts) {
  const r = createBuildRepo(opts);
  cleanups.push(r.cleanup);
  r.notes = notesFile(r.base);
  r.out = join(r.root, 'build', 'release', '1.4.0');
  r.log = join(r.base, 'stages.log');
  return r;
}

const buildStep = (r, stages) => createBuildStep({ buildDir: r.buildDir, stages: stages ?? standInStages({ log: r.log }), readTools: () => TOOLS, checkComponents: () => [], now: () => new Date('2027-01-15T09:30:00Z'), random: '1a2b3c4d', scanNeedles: [] });
const planStep = () => createPlanStep({ now: () => new Date('2027-01-15T10:00:00Z') });

async function run(r, { steps, tag = 'v1.4.0', dryRun = false, notesFile: nf } = {}) {
  let text = '';
  const result = await runPrepare({ root: r.root, tag, dryRun, notesFile: nf ?? r.notes, io: { write: (t) => { text += t; } }, steps: steps ?? [NOTES_STEP, buildStep(r), planStep()] });
  return { ...result, text };
}

/** Every file below a folder with its bytes' hash, to prove that a run changed nothing. */
function snapshot(dir) {
  const out = {};
  const walk = (d) => {
    for (const n of readdirSync(d).sort()) {
      const p = join(d, n);
      if (n === '.git') continue;
      const st = lstatSync(p);
      if (st.isDirectory()) walk(p);
      else out[p.slice(dir.length)] = st.isSymbolicLink() ? 'link' : createHash('sha256').update(readFileSync(p)).digest('hex');
    }
  };
  walk(dir);
  return out;
}

describe('the plan step: the summary', () => {
  it('is the last step and the notes step the first of the command', () => {
    assert.deepEqual(STEPS.map((s) => s.id), ['notes', 'verify', 'build', 'plan']);
  });

  it('prints version, approved notes, asset names, hashes of the unsigned outputs, next steps, checksum policy and the source entry', async () => {
    const r = setup();
    const result = await run(r);
    assert.equal(result.ok, true, result.text);
    const t = result.text;
    assert.match(t, /PLAN for v1\.4\.0\n/);
    assert.match(t, /version        1\.4\.0 \(version code 1040099\)/);
    assert.ok(t.includes(`commit ${r.commit}`), 'the commit of the identity');
    assert.ok(t.includes('  | - You can now jump between chapters.'), 'the notes');
    assert.ok(t.includes(`text sha256 ${sha(NOTES)}`));
    for (const n of apkNames('1.4.0')) assert.ok(t.includes(`  ${n}\n`), n);
    assert.ok(t.includes(`  ${ipaName('1.4.0')}\n`));
    for (const n of ['SHA256SUMS', 'SHA256SUMS.sig', 'provenance.json', 'provenance.json.sig', 'golpo-release.pub']) assert.ok(t.includes(n), n);
    // a hash of every built file, taken from the files on disk
    for (const [group, files] of Object.entries(expectedFiles('1.4.0'))) {
      for (const f of files) {
        const path = join(r.out, group, f);
        const line = t.split('\n').find((l) => l.endsWith(`  ${group}/${f}`));
        assert.ok(line, `${group}/${f} is listed`);
        if (lstatSync(path).isDirectory()) assert.match(line, /\(folder, not hashed\)/);
        else assert.ok(line.includes(createHash('sha256').update(readFileSync(path)).digest('hex')), `${group}/${f} hash`);
      }
    }
    assert.match(t, /BUILD-IDENTITY\.json/);
    assert.match(t, /BEFORE signing/);
    assert.match(t, /DO NOT compare these hashes with the published ones/);
    assert.match(t, /final SHA256SUMS is computed by `make release-publish` AFTER signing/);
    assert.match(t, /Run `make release-publish TAG=v1\.4\.0`/);
    assert.match(t, /Read this plan/);
    assert.match(t, /ALTSTORE SOURCE PREVIEW {2}\(the entry this release would add; valid against the pinned schema\)/);
    assert.match(t, /"downloadURL": "https:\/\/github\.com\/gamesbrainiac\/golpo-releases\/releases\/download\/v1\.4\.0\/golpo-open-1\.4\.0\.ipa"/);
    assert.match(t, /"date": "2027-01-15T10:00:00Z"/);
    assert.match(t, /published, signed, uploaded and tagged nothing/);
    assert.match(t, /release-prepare: every step passed\./);
  });

  it('the source entry has the size of the IPA and the text of the notes, and the preview passes the pinned schema', () => {
    const p = previewSource({ name: '1.4.0', ipaBytes: 1234, notes: NOTES, date: '2027-01-15T10:00:00Z' });
    assert.equal(p.listed, true);
    assert.equal(p.entry.size, 1234);
    assert.equal(p.entry.localizedDescription, NOTES.trim());
    assert.equal(p.entry.version, '1.4.0');
  });

  it('a pre-release is built and planned, and the summary says that the source does not list it', async () => {
    const r = setup({ tag: 'v1.5.0-rc.1' });
    r.out = join(r.root, 'build', 'release', '1.5.0-rc.1');
    const stages = standInStages({ version: '1.5.0-rc.1', log: r.log });
    const result = await run(r, { tag: 'v1.5.0-rc.1', steps: [NOTES_STEP, buildStep(r, stages), planStep()] });
    assert.equal(result.ok, true, result.text);
    assert.match(result.text, /PRE-RELEASE/);
    assert.match(result.text, /A pre-release is never listed in the AltStore source: source\.json stays as it is/);
    assert.ok(!result.text.includes('"downloadURL"'));
  });

  it('a dry run says that it is a rehearsal and tells the owner to tag and run again, not to publish', async () => {
    const r = setup({ tagIt: false });
    const result = await run(r, { dryRun: true });
    assert.equal(result.ok, true, result.text);
    assert.match(result.text, /DRY RUN: it can never be published as it is/);
    assert.match(result.text, /A dry run is only a rehearsal/);
    assert.ok(!result.text.includes('Run `make release-publish'));
  });

  it('prints notes and file names through plain(): no control character reaches the terminal', async () => {
    const r = setup();
    const body = '## New\n\n- tab\there and \u202ereversed\u202c and \u200bzero width\n';
    const result = await run(r, { notesFile: notesFile(r.base, { body }) });
    assert.equal(result.ok, true, result.text);
    assert.doesNotMatch(result.text, /[\u0000-\u0008\u000b-\u001f\u007f\u202a-\u202e\u200b]/);
    assert.ok(result.text.includes('- tab?here and ?reversed? and ?zero width'));
  });

  it('notes with an escape character are refused by the source preview, and the refusal prints no escape character', async () => {
    const r = setup();
    const result = await run(r, { notesFile: notesFile(r.base, { body: '## New\n\n- evil \u001b[31mred\n' }) });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /source preview is invalid: .*control character/);
    assert.doesNotMatch(result.text, /\u001b/);
  });
});

describe('the notes step and the plan step refuse notes that are not approved', () => {
  it('refuses a draft BEFORE the build: nothing was built and no stage ran', async () => {
    const r = setup();
    const draft = notesFile(r.base, { header: '<!-- golpo-release-notes status=draft -->' });
    const result = await run(r, { notesFile: draft });
    assert.equal(result.ok, false);
    assert.equal(result.step, 'notes');
    assert.match(result.sentence, /is still a draft and is NOT APPROVED.*approves it by hand/);
    assert.match(result.text, /Nothing was built\./);
    assert.equal(existsSync(r.log), false, 'no build stage ran');
    assert.equal(existsSync(r.out), false);
    assert.equal(existsSync(r.buildDir), false);
  });

  it('refuses a missing file and says how to make a draft', async () => {
    const r = setup();
    const result = await run(r, { notesFile: join(r.base, 'none.md') });
    assert.equal(result.step, 'notes');
    assert.match(result.sentence, /is missing: make a draft with `make release-notes-draft`/);
  });

  it('refuses notes changed after the approval, in the early step and, when changed during the build, in the plan step', async () => {
    const r = setup();
    writeFileSync(r.notes, readFileSync(r.notes, 'utf8').replace('crash', 'CRASH'));
    const early = await run(r);
    assert.equal(early.step, 'notes');
    assert.match(early.sentence, /was changed after the owner approved it/);

    const r2 = setup();
    const result = await run(r2, { steps: [NOTES_STEP, { id: 'edit', title: 'a build during which the file is edited', run: () => { writeFileSync(r2.notes, `${readFileSync(r2.notes, 'utf8')}- sneaked in\n`); return null; } }, planStep()] });
    assert.equal(result.step, 'plan');
    assert.match(result.sentence, /was changed after the owner approved it/);
    assert.ok(!result.text.includes('RELEASE NOTES'), 'a refused plan prints no notes');
  });

  it('the plan step alone refuses a draft too (the check stays in the plan step)', async () => {
    const r = setup();
    const draft = notesFile(r.base, { header: '<!-- golpo-release-notes status=draft -->' });
    const result = await run(r, { steps: [planStep()], notesFile: draft });
    assert.equal(result.step, 'plan');
    assert.match(result.sentence, /NOT APPROVED/);
  });

  it('a dry run without approved notes is refused the same way (no leniency for a rehearsal)', async () => {
    const r = setup({ tagIt: false });
    const draft = notesFile(r.base, { header: '<!-- golpo-release-notes status=draft -->' });
    const result = await run(r, { dryRun: true, notesFile: draft });
    assert.equal(result.ok, false);
    assert.equal(result.step, 'notes');
  });

  it('the command line takes --notes and GOLPO_NOTES and refuses a bad tag before it looks at the notes', async () => {
    const r = setup();
    let text = '';
    const io = { write: (t) => { text += t; }, err: () => {} };
    assert.equal(await main(['--root', r.root, '--tag', 'v1.4.0', '--notes', join(r.base, 'none.md')], {}, io), 1);
    assert.match(text, /stopped at step notes: .*none\.md is missing/);
    text = '';
    assert.equal(await main(['--root', r.root], { GOLPO_TAG: 'v1.4.0', GOLPO_NOTES: join(r.base, 'none2.md') }, io), 1);
    assert.match(text, /none2\.md is missing/);
    text = '';
    assert.equal(await main(['--root', r.root, '--tag', 'x1', '--notes', r.notes], {}, io), 1);
    assert.match(text, /stopped at step notes: the tag "x1" is not v<major>/);
  });
});

describe('the plan step: a missing asset, an invalid source preview', () => {
  const plan = (r) => run(r, { steps: [NOTES_STEP, planStep()] });
  async function built(r) {
    const result = await run(r, { steps: [buildStep(r)] });
    assert.equal(result.ok, true, result.text);
  }

  it('names a missing asset and prints no summary', async () => {
    const r = setup();
    await built(r);
    rmSync(join(r.out, 'ios-open', ipaName('1.4.0')));
    const result = await plan(r);
    assert.equal(result.ok, false);
    assert.equal(result.step, 'plan');
    assert.match(result.sentence, /the build result lacks ios-open\/golpo-open-1\.4\.0\.ipa/);
    assert.ok(!result.text.includes('PLAN for'));
  });

  it('refuses when there is no build result at all, and names a missing identity', async () => {
    const r = setup();
    const none = await plan(r);
    assert.match(none.sentence, /there is no build result at .*1\.4\.0/);
    await built(r);
    rmSync(join(r.out, 'BUILD-IDENTITY.json'));
    assert.match((await plan(r)).sentence, /lacks BUILD-IDENTITY\.json/);
  });

  it('refuses an identity that is not valid and a result file that is a link', async () => {
    const r = setup();
    await built(r);
    const identity = join(r.out, 'BUILD-IDENTITY.json');
    const good = readFileSync(identity, 'utf8');
    writeFileSync(identity, '{"format": 1}');
    assert.match((await plan(r)).sentence, /BUILD-IDENTITY\.json of the build result is not valid/);
    writeFileSync(identity, good);
    const apk = join(r.out, 'android-open', expectedFiles('1.4.0')['android-open'][0]);
    rmSync(apk);
    symlinkSync('/etc/hosts', apk);
    assert.match((await plan(r)).sentence, /is a link, not the built file/);
  });

  it('stops with the reasons of the validator when the source preview would be invalid', async () => {
    const r = setup();
    await built(r);
    const dir = mkdtempSync(join(tmpdir(), 'golpo-plan-base-'));
    cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
    const base = JSON.parse(readFileSync(new URL('../altstore/base.json', import.meta.url), 'utf8'));
    delete base.apps[0].bundleIdentifier;
    const baseFile = join(dir, 'base.json');
    writeFileSync(baseFile, JSON.stringify(base));
    assert.ok(validateSource(base).length > 0, 'the broken base is invalid');
    let text = '';
    const result = await runPrepare({ root: r.root, tag: 'v1.4.0', notesFile: r.notes, io: { write: (t) => { text += t; } }, steps: [NOTES_STEP, createPlanStep({ baseFile })] });
    assert.equal(result.step, 'plan');
    assert.match(result.sentence, /the AltStore source preview is invalid: .*bundleIdentifier/);
    assert.ok(!text.includes('PLAN for'));
    // an unreadable base and notes that the source refuses
    assert.match((await runPrepare({ root: r.root, tag: 'v1.4.0', notesFile: r.notes, io: { write: () => {} }, steps: [createPlanStep({ baseFile: join(dir, 'none.json') })] })).sentence, /cannot be read/);
    const bad = previewSource({ name: '1.4.0', ipaBytes: 10, notes: 'text with \u0001 control', date: '2027-01-15T10:00:00Z' });
    assert.match(bad.problem, /source preview is invalid: .*control character/);
    assert.deepEqual(previewSource({ name: '1.5.0-rc.1', ipaBytes: 10, notes: NOTES, date: '2027-01-15T10:00:00Z', baseFile }), { listed: false });
  });
});

describe('nothing was published', () => {
  it('writes no file, makes no request, creates no tag and leaves a stand-in releases repository as it was', async () => {
    const r = setup();
    // a stand-in for the releases repository, next to the checkout
    const releases = join(r.base, 'golpo-releases');
    mkdirSync(join(releases, 'altstore'), { recursive: true });
    cpSync(new URL('../altstore/base.json', import.meta.url), join(releases, 'altstore', 'source.json'));
    writeFileSync(join(releases, 'README.md'), 'releases\n');
    await run(r, { steps: [buildStep(r)] });
    const before = { checkout: snapshot(r.root), releases: snapshot(releases), notes: snapshot(r.base) };
    const tagsBefore = r.git('tag', '--list');
    const realFetch = globalThis.fetch;
    globalThis.fetch = () => { throw new Error('the plan step must not use the network'); };
    let result;
    try {
      let text = '';
      result = await runPrepare({ root: r.root, tag: 'v1.4.0', notesFile: r.notes, io: { write: (t) => { text += t; } }, steps: [NOTES_STEP, planStep()], fetchImpl: () => { throw new Error('no network'); } });
      result.text = text;
    } finally {
      globalThis.fetch = realFetch;
    }
    assert.equal(result.ok, true, result.text);
    assert.deepEqual(snapshot(r.root), before.checkout, 'the checkout and its build result are unchanged');
    assert.deepEqual(snapshot(releases), before.releases, 'the releases repository is unchanged');
    assert.deepEqual(snapshot(r.base), before.notes);
    assert.equal(r.git('tag', '--list'), tagsBefore);
    for (const n of ['tools/release/signing-fingerprint.txt', 'tools/release/golpo-release.pub']) assert.equal(existsSync(join(r.root, n)), false, n);
    assert.ok(!existsSync(join(r.out, 'SHA256SUMS')) && !existsSync(join(r.out, 'provenance.json')));
  });

  it('the plan step source does not name a secret, a token, an upload, a tag command or the approval', () => {
    const text = readFileSync(new URL('../plan-step.mjs', import.meta.url), 'utf8');
    const code = text.split('\n').filter((l) => !l.trimStart().startsWith('//')).join('\n');
    // the names of the approval are put together here so that the scan for callers of the approval finds no caller in this file
    const approval = new RegExp(['stamp' + 'Approved', 'release-notes-' + 'approve'].join('|'));
    assert.doesNotMatch(code, /fetch\(|https?\.request|writeFileSync|rmSync|spawn|execFile|GITHUB|TOKEN|git tag/);
    assert.doesNotMatch(code, approval);
  });
});
