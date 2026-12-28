// `make release-prepare TAG=<tag>` (add-open-distribution task 4.5; owner decision of 2026-12-26: a release is built on
// the owner's Mac, nothing is built or published by GitHub).
//
// The command is a list of STEPS that run in order and stop at the first failure, each { id, title, run(context) }
// returning null on success or ONE plain sentence on failure: `notes` (4.7, plan-step.mjs: the notes file must be approved and
// unchanged; it runs first so that unapproved notes are found in a second and not after the build), `verify`, `build` (4.6,
// build-step.mjs: the four artefact groups in build/release/<version>/, built in a clean copy in /Users/Shared/golpo-build)
// and `plan` (4.7, plan-step.mjs: checks the notes again, prints the plan summary and the AltStore source preview; the run
// ends there). Signing and publishing are `make release-publish` (4.9), not a step. Nothing is built before `verify` passed.
//
// `verify` checks, cheapest first, and stops at the first that fails:
//   tag shape, tag on the default branch and version match (check-version.mjs), the owner's plugin key in the app and not
//   the TEST ONLY one (first-party-packages.mjs), every plugin of a release build (app/release_plugins) signed with it and
//   equal to its sources (bundle-plugins.sh), no APK on a release of the code repository (no-binaries.mjs), the
//   docker guard, no deferred scenario of a released capability, then the slow test steps `make check`,
//   `make flavour-parity`, `make coverage` and `make audit` (they run on this machine whatever the owner chooses).
//   DRY_RUN=1 runs it on a branch with no tag: the tag need not exist, the default branch is not asked, and the TEST ONLY
//   plugin key and a "could not check" of the no-APK check are reported and passed.
//
// TAGS AND OUTPUT ARE UNTRUSTED TEXT: the tag must match a strict pattern before it goes anywhere, every command is
// started with an argument list (no shell), and text printed from a command is stripped of control characters.
//
// CLI: node prepare.mjs [--tag <tag>] [--dry-run] [--root <repo>] [--code-repo <owner/name>] [--api <local fake url>]
//        [--default-branch <ref>] [--notes <approved notes file>]; without --tag the environment variable GOLPO_TAG is read (the Makefile sets it, with
//        GOLPO_DRY_RUN and GOLPO_NOTES, so no shell ever sees the tag). Exit 0 when every step passed, 1 when one stopped, 2 on bad usage.
import { spawn, spawnSync } from 'node:child_process';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkVersion } from './check-version.mjs';
import { APP_KEYS_FILE, PackagesError, RELEASE_DIR, appHoldsTestKey } from './first-party-packages.mjs';
import { VersionError, computeVersion } from './version.mjs';
import { NOTES_STEP, PLAN_STEP } from './plan-step.mjs';
import { apiBase, checkNoBinaries, codeRepoSlug, plain } from './no-binaries.mjs';
import { BUILD_STEP } from './build-step.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const TAG_SHAPE = /^v\d{1,4}\.\d{1,2}\.\d{1,2}(?:-rc\.\d{1,2})?$/;

// ------------------------------------------------------------------------------------------------ running commands

/** Runs a command with an argument list; output goes to io.write as it comes and the last lines are kept. */
function runCommand(command, args, { cwd, io }) {
  return new Promise((done) => {
    const child = spawn(command, args, { cwd, stdio: ['ignore', 'pipe', 'pipe'] });
    let kept = '';
    const take = (chunk) => {
      const text = chunk.toString('utf8');
      io.write(text);
      kept = (kept + text).slice(-20000);
    };
    child.stdout.on('data', take);
    child.stderr.on('data', take);
    child.on('error', (e) => done({ status: null, output: `${e.message}\n` }));
    child.on('close', (status) => done({ status, output: kept }));
  });
}

/** The line that names what failed: the first line that mentions a scenario, else the last line printed. */
export function failureLine(output) {
  const lines = output.split('\n').map((l) => l.replace(/[^\x20-\x7e]/g, ' ').trim()).filter(Boolean);
  const scenario = lines.find((l) => /scenario/i.test(l));
  return scenario ?? lines.at(-1) ?? '(it printed nothing)';
}

// ------------------------------------------------------------------------------------------------ the checks of verify

const slow = (id, title, make) => ({
  id, title,
  async run(ctx) {
    const r = await runCommand('make', ['-C', ctx.root, make], { cwd: ctx.root, io: ctx.io });
    if (r.status === 0) return null;
    const why = r.status === null ? `could not be started (${plain(failureLine(r.output), 100)})` : `failed with exit code ${r.status}`;
    return `\`make ${make}\` ${why}; it printed: ${plain(failureLine(r.output), 160)}`;
  },
});

export const VERIFY_CHECKS = [
  {
    id: 'tag-shape', title: 'the tag has the shape v<major>.<minor>.<patch> or -rc.<n>',
    async run(ctx) {
      if (typeof ctx.tag !== 'string' || !TAG_SHAPE.test(ctx.tag)) {
        return `the tag ${JSON.stringify(plain(ctx.tag ?? '', 40))} is not v<major>.<minor>.<patch> or v<major>.<minor>.<patch>-rc.<n>, for example v1.4.0`;
      }
      try { computeVersion(ctx.tag); } catch (e) {
        if (e instanceof VersionError) return `the tag ${ctx.tag} is not allowed: ${plain(e.message, 160)}`;
        throw e;
      }
      return null;
    },
  },
  {
    id: 'tag-on-default-branch', title: 'the tag points at the checked-out commit and that commit is on the default branch',
    async run(ctx) {
      if (ctx.dryRun) return { skipped: 'dry run: no tag is needed' };
      const git = (...a) => spawnSync('git', ['-C', ctx.root, ...a], { encoding: 'utf8' });
      const tagged = git('rev-parse', '--verify', '--quiet', `refs/tags/${ctx.tag}^{commit}`);
      if (tagged.status !== 0) return `the tag ${ctx.tag} does not exist in this repository (create it first, or use DRY_RUN=1 to try a branch)`;
      const head = git('rev-parse', '--verify', 'HEAD');
      if (head.stdout.trim() !== tagged.stdout.trim()) return `the checked-out commit is not the one tag ${ctx.tag} points at: check out the tag first`;
      const tip = git('rev-parse', '--verify', '--quiet', `${ctx.defaultBranch}^{commit}`);
      if (tip.status !== 0) return `the default branch ${plain(ctx.defaultBranch, 40)} cannot be found in this repository`;
      if (git('merge-base', '--is-ancestor', tagged.stdout.trim(), tip.stdout.trim()).status !== 0) {
        return `the tag ${ctx.tag} is not on the default branch ${plain(ctx.defaultBranch, 40)}`;
      }
      return null;
    },
  },
  {
    id: 'version-match', title: 'pubspec.yaml and CHANGELOG.md agree with the tag',
    async run(ctx) {
      const r = checkVersion(ctx.tag, { root: ctx.root, ancestry: false });
      return r.ok ? null : `the version does not match the tag: ${r.problems.map((p) => plain(p, 200)).join('; ')}`;
    },
  },
  {
    id: 'plugin-key', title: "the app holds the owner's plugin key, not the TEST ONLY key",
    async run(ctx) {
      let testOnly;
      try { testOnly = appHoldsTestKey(ctx.root); } catch (e) {
        if (e instanceof PackagesError) return `the plugin key of the app cannot be read: ${plain(e.message, 200)}`;
        throw e;
      }
      if (!testOnly) return null;
      const why = `the app still holds the TEST ONLY plugin key (${APP_KEYS_FILE}), so the plugins of a finished app would not work; the owner puts the real key in first, as docs/first-party-key.md says`;
      return ctx.dryRun ? { skipped: `${why}; a real run stops here, a dry run goes on` } : why;
    },
  },
  {
    id: 'plugins-signed', title: "every plugin of the release bundle is signed with the owner's key and is what its sources give",
    async run(ctx) {
      // only a dry run gets here with the TEST ONLY key
      if (appHoldsTestKey(ctx.root)) return { skipped: 'the app holds the TEST ONLY plugin key, so no plugin can be signed yet' };
      const r = await runCommand('sh', [join(ctx.root, 'tools', 'bundle-plugins.sh'), '--check', '--release'], { cwd: ctx.root, io: ctx.io });
      if (r.status === 0) return null;
      const found = r.output.split('\n').flatMap((l) => /^first-party-packages: (.*)$/.exec(l)?.[1] ?? []);
      const why = found.length ? found.map((l) => plain(l, 200)).join('; ') : plain(failureLine(r.output), 200);
      return `the plugins of the release bundle (${RELEASE_DIR}) are not ready for a release: ${why}; the owner signs them (make sign-first-party KEY=<file>, then make bundle-plugins RELEASE=1), as docs/first-party-key.md says`;
    },
  },
  {
    id: 'no-binaries', title: 'no release of the code repository carries an APK',
    async run(ctx) {
      const base = apiBase(ctx.api);
      const slug = codeRepoSlug(ctx.root, ctx.codeRepo);
      const r = base === null
        ? { status: 'unchecked', reason: 'the API address is not api.github.com' }
        : await checkNoBinaries({ slug, api: base, fetchImpl: ctx.fetch });
      if (r.status === 'clean') return null;
      if (r.status === 'found') return `a release of the code repository carries an APK (${r.apks.slice(0, 3).join(', ')}${r.apks.length > 3 ? ', ...' : ''}): remove it, the code repository hosts no binary`;
      const why = slug === null && base !== null ? 'no GitHub repository is known for this checkout (give CODE_REPO or set the origin remote)' : r.reason;
      if (ctx.dryRun) return { skipped: `could not check that no release of the code repository carries an APK (${why}); a dry run goes on` };
      return `could not check that no release of the code repository carries an APK (${why}); a real run stops here, try again with a network (or DRY_RUN=1 to go on without this check)`;
    },
  },
  {
    id: 'docker-guard', title: 'the docker guard finds no docker use',
    async run(ctx) {
      const r = await runCommand('sh', [join(here, '..', 'guardrails', 'no-docker.sh')], { cwd: ctx.root, io: ctx.io });
      return r.status === 0 ? null : `the docker guard failed (exit ${r.status}); it printed: ${plain(failureLine(r.output), 160)}`;
    },
  },
  {
    id: 'deferred-released', title: 'no deferred scenario belongs to a released capability',
    async run(ctx) {
      const r = spawnSync(process.execPath, [join(here, '..', 'trace', 'trace.mjs'), '--json', '--root', ctx.root], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
      let report;
      try { report = JSON.parse(r.stdout); } catch { return `the trace check gave no readable result (exit ${r.status}): ${plain(failureLine(r.stderr || r.stdout), 160)}`; }
      const left = report.archivedWip ?? [];
      if (left.length === 0) return null;
      const first = left[0];
      return `scenario "${plain(first.name, 100)}" of the released capability ${plain(first.capability, 60)} is still deferred (@wip ${plain(first.taskId ?? '', 20)}, ${plain(first.path, 120)}:${first.line})${left.length > 1 ? `, and ${left.length - 1} more` : ''}`;
    },
  },
  slow('make-check', 'make check passes', 'check'),
  slow('flavour-parity', 'make flavour-parity passes', 'flavour-parity'),
  slow('coverage', 'make coverage passes', 'coverage'),
  slow('audit', 'make audit passes', 'audit'),
];

async function verify(ctx) {
  for (const [i, check] of VERIFY_CHECKS.entries()) {
    ctx.io.write(`  verify ${i + 1}/${VERIFY_CHECKS.length}: ${check.title}\n`);
    const result = await check.run(ctx);
    if (result && typeof result === 'object') ctx.io.write(`    skipped: ${result.skipped}\n`);
    else if (typeof result === 'string') return result;
  }
  return null;
}

/** The steps in order. `notes` is first so that unapproved notes cost a second, not a build (4.7); `plan` (4.7) is last and ends the run; 4.9 is a separate command. */
/** The notes step checks the tag shape first (a bad tag is named as such, as verify would), then the notes. */
const NOTES_FIRST = { ...NOTES_STEP, run: async (ctx) => (await VERIFY_CHECKS[0].run(ctx)) ?? NOTES_STEP.run(ctx) };
export const STEPS = [NOTES_FIRST, { id: 'verify', title: 'check that this commit may be released', run: verify }, BUILD_STEP, PLAN_STEP];

// ------------------------------------------------------------------------------------------------ the command

/** Runs the steps; returns { ok, step, sentence } and never throws for a failed step. */
export async function runPrepare({ root, tag, dryRun = false, codeRepo, api, defaultBranch = 'origin/main', notesFile, io = {}, fetchImpl = fetch, steps = STEPS }) {
  const out = { write: io.write ?? ((t) => process.stdout.write(t)) };
  const ctx = { root: resolve(root), tag, dryRun, codeRepo, api, defaultBranch, notesFile, io: out, fetch: fetchImpl };
  out.write(`release-prepare ${plain(tag ?? '', 40)}${dryRun ? ' (DRY RUN: nothing is built or published)' : ''}\n`);
  for (const [i, step] of steps.entries()) {
    out.write(`step ${i + 1}/${steps.length} ${step.id}: ${step.title}\n`);
    const sentence = await step.run(ctx);
    if (sentence) {
      out.write(`release-prepare stopped at step ${step.id}: ${sentence}. ${step.stopped ?? 'Nothing was built.'}\n`);
      return { ok: false, step: step.id, sentence };
    }
  }
  out.write('release-prepare: every step passed.\n');
  return { ok: true, step: null, sentence: '' };
}

export async function main(argv, env = process.env, io = {}) {
  const err = io.err ?? ((t) => process.stderr.write(t));
  const usage = (why) => { err(`release-prepare: ${why}; usage: make release-prepare TAG=v1.4.0 [DRY_RUN=1]\n`); return 2; };
  const opts = { root: join(here, '..', '..') };
  const valued = { '--tag': 'tag', '--root': 'root', '--code-repo': 'codeRepo', '--api': 'api', '--default-branch': 'defaultBranch', '--notes': 'notesFile' };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a in valued) {
      if (i + 1 >= argv.length) return usage(`${a} needs a value`);
      opts[valued[a]] = argv[(i += 1)];
    } else if (a === '--dry-run') opts.dryRun = true;
    else return usage(`unknown argument ${plain(a, 30)}`);
  }
  opts.tag ??= env.GOLPO_TAG;
  if (opts.tag === undefined || opts.tag === '') return usage('give TAG=<tag>, for example TAG=v1.4.0');
  const flag = env.GOLPO_DRY_RUN ?? '';
  if (flag !== '' && flag !== '1') return usage('DRY_RUN must be 1 or empty');
  if (flag === '1') opts.dryRun = true;
  opts.codeRepo ??= env.GOLPO_CODE_REPO;
  opts.notesFile ??= env.GOLPO_NOTES || undefined;
  const r = await runPrepare({ ...opts, io });
  return r.ok ? 0 : 1;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = await main(process.argv.slice(2));
