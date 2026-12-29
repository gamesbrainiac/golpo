// Fixtures of the @release-pipeline scenarios (task OPN-414): a throwaway tagged repository, the real steps of
// `make release-prepare` (tools/release/prepare.mjs) with stand-in build stages, a throwaway neutral build folder and a
// fake releases API. Nothing here starts Flutter, Gradle or Xcode, makes a request to GitHub, or holds a real key: the
// keys of the signing scenarios are made at run time in a temporary folder and deleted with it.
import { spawnSync } from 'node:child_process';
import { existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createBuildStep } from '../../release/build-step.mjs';
import { PIN_FILES } from '../../release/provenance.mjs';
import { NOTES_STEP, createPlanStep } from '../../release/plan-step.mjs';
import { STEPS, runPrepare } from '../../release/prepare.mjs';
import { createHash } from 'node:crypto';
import { createPrepareRepo, startFakeApi } from '../../release/test/prepare-fixture.mjs';
import { TOOLS, VERSIONS_ENV, readLog, standInStages } from '../../release/test/build-step-fixture.mjs';

export const NOTES = '## What is new\n\n- You can now jump between chapters.\n- Fixed a crash on start.\n';
export const ALL_GATES = ['check', 'flavour-parity', 'coverage', 'audit'];
export const STAGES = ['packages', 'android-store', 'android-open', 'ios-store', 'ios-open'];

/** Every file below a folder with its bytes, to prove that a run changed nothing. */
export function snapshot(dir) {
  const out = {};
  const walk = (d) => {
    for (const n of readdirSync(d).sort()) {
      if (n === '.git') continue;
      const p = join(d, n);
      if (lstatSync(p).isDirectory()) walk(p);
      else out[p.slice(dir.length)] = readFileSync(p).toString('base64');
    }
  };
  walk(dir);
  return out;
}

/**
 * A release situation. version: the version in pubspec.yaml and the changelog; tag: the tag (default v<version>);
 * failing, wipInReleased: as createPrepareRepo; dockerUse: a release script that runs `docker`; later: one more commit on
 * main after the tag, with the tag checked out (detached).
 */
export async function createRelease({ version = '1.4.0', tag = `v${version}`, tagIt = true, failing, wipInReleased, dockerUse = false, later = false } = {}) {
  const repo = createPrepareRepo({ version, failing, wipInReleased, tagIt: false });
  const base = mkdtempSync(join(tmpdir(), 'golpo-release-run-'));
  const { root, git } = repo;
  for (const file of PIN_FILES) {
    mkdirSync(join(root, file, '..'), { recursive: true });
    writeFileSync(join(root, file), file === 'tools/versions.env' ? VERSIONS_ENV : `pin ${file}\n`);
  }
  writeFileSync(join(root, '.gitignore'), '.ran\nbuild/\n');
  if (dockerUse) {
    mkdirSync(join(root, 'tools', 'release'), { recursive: true });
    writeFileSync(join(root, 'tools', 'release', 'build-step.sh'), '#!/bin/sh\ndocker run --rm builder make apk\n');
  }
  git('add', '-A');
  git('commit', '-q', '-m', 'chore: pins');
  if (tagIt) git('tag', tag);
  const tagged = git('rev-parse', 'HEAD');
  let tip = tagged;
  if (later) {
    writeFileSync(join(root, 'later.txt'), 'a change after the tag\n');
    git('add', '-A');
    git('commit', '-q', '-m', 'feat: a change after the tag');
    tip = git('rev-parse', 'HEAD');
    git('checkout', '-q', '--detach', tag);
  }
  const api = await startFakeApi();
  const notes = join(base, 'notes.md');
  // the line the owner's approval leaves, written by hand as the existing tests do: no helper here calls the approval
  writeFileSync(notes, `<!-- golpo-release-notes status=approved sha256=${createHash('sha256').update(NOTES, 'utf8').digest('hex')} -->\n${NOTES}`);
  const release = {
    ...repo,
    base,
    tag,
    version,
    tagged,
    tip,
    api,
    notes,
    buildDir: join(base, 'golpo-build'),
    log: join(base, 'stages.log'),
    out: join(root, 'build', 'release', version),
    requests: [],
    cleanup: async () => {
      repo.cleanup();
      rmSync(base, { recursive: true, force: true });
      await api.close();
    },
    stages: () => readLog(release.log).map((l) => l.split(' ')[0]),
    /** The steps of the real command, with stand-ins for the commands that build. */
    steps({ failStage, tools = TOOLS, upTo } = {}) {
      const build = createBuildStep({
        buildDir: release.buildDir,
        stages: standInStages({ version, log: release.log, fail: failStage }),
        readTools: () => tools,
        checkComponents: () => [],
        now: () => new Date('2027-01-15T09:30:00Z'),
        random: '1a2b3c4d',
        scanNeedles: [],
      });
      const all = [STEPS[0], STEPS[1], build, createPlanStep({ now: () => new Date('2027-01-15T10:00:00Z') })];
      return upTo === 'build' ? all.slice(0, 3) : all;
    },
    /** Runs the command; the result carries the text it printed. Every request to the fake API is noted with its method. */
    async run({ tag: asked = tag, dryRun = false, notesFile = notes, ...stepOptions } = {}) {
      let text = '';
      const fetchImpl = (url, init) => {
        release.requests.push(`${init?.method ?? 'GET'} ${String(url)}`);
        return fetch(url, init);
      };
      const result = await runPrepare({
        root, tag: asked, dryRun, defaultBranch: 'main', codeRepo: 'owner/code', api: api.url, notesFile,
        io: { write: (t) => { text += t; } }, fetchImpl, steps: release.steps(stepOptions),
      });
      return { ...result, text };
    },
  };
  return release;
}

/** A node script of tools/release in a repository, with its output. */
export function node(script, args, { cwd, env } = {}) {
  const r = spawnSync(process.execPath, [script, ...args], { cwd, encoding: 'utf8', env: env ?? process.env });
  return { code: r.status, out: `${r.stdout}${r.stderr}` };
}

export const exists = existsSync;
