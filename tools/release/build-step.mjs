// The `build` step of `make release-prepare` (add-open-distribution task 4.6; design D6). It builds the four artefact
// groups of a release on THIS Mac with the pinned toolchain, signs nothing and publishes nothing:
//
//   android-store/golpo-store-<version>.aab                  the store bundle, placeholder (debug) signature
//   android-open/PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-<abi>.apk   (universal + 3 ABIs), the note and BUILD-RECORD.json
//   ios-store/golpo-store-<version>.xcarchive                the store archive, UNSIGNED (flutter build ipa --no-codesign)
//   ios-open/golpo-open-<version>.ipa                        the open IPA, UNSIGNED, and BUILD-RECORD.json
//   BUILD-IDENTITY.json                                      the builder identity (format at the top of provenance.mjs)
// all in build/release/<version>/ of the repository.
//
// THE BUILD FOLDER. Everything is built from a clean copy of the tagged commit in the neutral folder
// /Users/Shared/golpo-build, so that no path of the owner's checkout or home folder can get into a build (the compiled
// Dart snapshot names the build folder). The step
//   - creates the folder itself and REFUSES to run when it exists already (it never reuses, never empties and never
//     deletes a folder that this run did not create: the owner looks at it first);
//   - writes the marker `.golpo-build-run`, holding the id of this run, as the first file, and deletes the folder
//     afterwards, also after a failure or an interrupt (Ctrl-C, SIGTERM), only when the marker still holds the run's id;
//   - deletes nothing but that one folder: the path is a constant, a link in its place is refused.
// The Dart packages are fetched into `.pub-cache` inside the folder (PUB_CACHE), not into the home folder; the store archive stage runs with a HOME and a
// Flutter SDK inside the folder too (realStages), because its debug symbols name Xcode's DerivedData folder and the SDK.
// The copy is `git init` + `git fetch <checkout> <tag>` + `git checkout`: committed content only, no uncommitted file of
// the checkout can get in. DRY_RUN=1 without a tag builds HEAD instead.
//
// BEFORE BUILDING it reads the tools as they report themselves (toolchain.mjs) and stops when one differs from its pin in
// tools/versions.env (Flutter, Dart, Node, JDK major, Android build-tools; Xcode has no pin and is only recorded).
// AFTER BUILDING it checks that the source stayed the tagged commit (the BUILD-RECORD.json of both builds say `clean`),
// copies the groups out, and searches INSIDE every artefact (path-scan.mjs: the unzipped APKs, the AAB, the IPA, the
// archives within them, the compiled libraries, the plists) for the user name and for the paths of this Mac's home folder
// and of the checkout. Any hit stops the run and removes the result.
//
// A failed run leaves NO result: build/release/<version> is removed. A run starts by removing the result of an older one
// (that folder is git-ignored build output). Tests replace the commands (`stages`) and the folder (`buildDir`).
import { createHash, randomBytes } from 'node:crypto';
import { homedir } from 'node:os';
import { cpSync, existsSync, lstatSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { NOTE_NAME, RECORD_NAME, SHIPPED_ABIS, UNIVERSAL, fileName } from './android-open-check.mjs';
import { ipaName } from './assets.mjs';
import { plain } from './no-binaries.mjs';
import { needles, scanArtefacts } from './path-scan.mjs';
import { IDENTITY_NAME, PIN_FILES, parseIdentity } from './provenance.mjs';
import { missingComponents, parsePins, pinProblems, readToolchain } from './toolchain.mjs';
import { computeVersion } from './version.mjs';

/** The one folder this step builds in and deletes. */
export const BUILD_DIR = '/Users/Shared/golpo-build';
export const MARKER = '.golpo-build-run';
const GROUPS = ['android-store', 'android-open', 'ios-store', 'ios-open'];
const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');

/** `20270115T093000Z-1a2b3c4d`: the UTC start of the run and 8 random hex digits. */
export const makeRunId = (now = new Date(), random = randomBytes(4).toString('hex')) => `${now.toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z')}-${random}`;

/** The files (or folders) each group must hold, relative to build/release/<group>/. */
export function expectedFiles(name) {
  return {
    'android-store': [`golpo-store-${name}.aab`],
    'android-open': [...[UNIVERSAL, ...SHIPPED_ABIS].map((abi) => fileName(name, abi)), NOTE_NAME, RECORD_NAME],
    'ios-store': [`golpo-store-${name}.xcarchive`],
    'ios-open': [ipaName(name), RECORD_NAME],
  };
}

/** The real commands, run inside the copy: [{ id, title, command, args }]. */
export function realStages({ tag, usesFvm, copy, flutterVersion, home = homedir(), env = process.env }) {
  const flutter = usesFvm ? ['fvm', ['flutter']] : ['flutter', []];
  // The store archive keeps its debug symbols (dSYMs), and these name two folders under the home folder: Xcode's
  // DerivedData (the first dry runs found /Users/<name>/Library/Developer/Xcode/DerivedData in them) and the Flutter SDK
  // (the compiled plugin sources name it). So that one stage runs with a HOME inside the neutral folder (Xcode takes the home
  // folder from CFFIXED_USER_HOME, not from HOME) and with a copy of the SDK there (a clone, which costs no disk space).
  // The caches that are slow to fill are pointed back to the real ones.
  const sdkFrom = join(env.FVM_CACHE_PATH ?? join(home, 'fvm'), 'versions', String(flutterVersion));
  const neutralCache = join(copy, '.fvm-cache');
  const neutralHome = {
    HOME: join(copy, '.home'),
    CFFIXED_USER_HOME: join(copy, '.home'),
    FVM_CACHE_PATH: neutralCache,
    CP_HOME_DIR: env.CP_HOME_DIR ?? join(home, '.cocoapods'),
    CP_CACHE_DIR: env.CP_CACHE_DIR ?? join(home, 'Library', 'Caches', 'CocoaPods'),
  };
  return [
    { id: 'packages', title: 'fetch the Dart packages of the lock file', command: flutter[0], args: [...flutter[1], 'pub', 'get', '--enforce-lockfile'] },
    { id: 'android-store', title: 'build the store AAB', command: 'bash', args: ['tools/release/build-store.sh', 'aab', tag] },
    { id: 'android-open', title: 'build the four open APKs', command: 'bash', args: ['tools/release/build-android-open.sh', tag] },
    { id: 'neutral-sdk', title: 'clone the Flutter SDK into the neutral folder', command: 'mkdir', args: ['-p', join(neutralCache, 'versions')] },
    { id: 'neutral-sdk-copy', title: 'clone the Flutter SDK into the neutral folder (copy)', command: 'cp', args: ['-c', '-R', sdkFrom, join(neutralCache, 'versions', String(flutterVersion))] },
    { id: 'ios-store', title: 'build the unsigned store archive', command: 'bash', args: ['tools/release/build-store.sh', 'archive', tag], env: neutralHome },
    { id: 'ios-open', title: 'build the unsigned open IPA', command: 'bash', args: ['tools/release/make-ipa.sh', tag] },
  ];
}

/** Runs a command with an argument list; its output goes to io.write and the last lines are kept. */
function runStreaming(command, args, { cwd, env, io, current }) {
  return new Promise((done) => {
    const child = spawn(command, args, { cwd, env, stdio: ['ignore', 'pipe', 'pipe'] });
    current.child = child;
    let kept = '';
    const take = (chunk) => {
      const text = chunk.toString('utf8');
      io.write(text);
      kept = (kept + text).slice(-8000);
    };
    child.stdout.on('data', take);
    child.stderr.on('data', take);
    child.on('error', (e) => done({ status: null, output: `${e.message}\n` }));
    child.on('close', (status, signal) => {
      current.child = null;
      done({ status, signal, output: kept });
    });
  });
}

const lastLine = (output) => output.split('\n').map((l) => l.replace(/[^\x20-\x7e]/g, ' ').trim()).filter(Boolean).at(-1) ?? '(it printed nothing)';
const git = (cwd, args) => spawnSync('git', ['-C', cwd, ...args], { encoding: 'utf8', maxBuffer: 1 << 26 });

/**
 * Removes the build folder when, and only when, this run created it: `dir` must be the folder the step was given, a real
 * folder (not a link) with the marker of `runId` inside. Returns null or one sentence.
 */
export function removeOwnFolder(dir, runId) {
  let marker;
  try {
    if (lstatSync(dir).isSymbolicLink() || !lstatSync(dir).isDirectory()) return `${dir} is not a plain folder any more, so it was left alone`;
    marker = readFileSync(join(dir, MARKER), 'utf8');
  } catch (error) {
    return error.code === 'ENOENT' ? null : `${dir} could not be checked (${plain(error.code ?? error.message, 40)}), so it was left alone`;
  }
  if (marker !== `${runId}\n`) return `${dir} holds the marker of another run, so it was left alone`;
  try {
    rmSync(dir, { recursive: true, force: true });
  } catch {
    spawnSync('chmod', ['-R', 'u+rwX', dir]);
    try {
      rmSync(dir, { recursive: true, force: true });
    } catch (error) {
      return `${dir} could not be deleted (${plain(error.code ?? error.message, 40)}): delete it by hand`;
    }
  }
  return existsSync(dir) ? `${dir} could not be deleted completely: delete it by hand` : null;
}

/** The commit to build: the tag's, or (dry run, no tag) HEAD. Returns { commit, ref } or { problem }. */
function resolveCommit(root, tag, dryRun) {
  const tagged = git(root, ['rev-parse', '--verify', '--quiet', `refs/tags/${tag}^{commit}`]);
  if (tagged.status === 0 && /^[0-9a-f]{40}$/.test(tagged.stdout.trim())) return { commit: tagged.stdout.trim(), ref: `refs/tags/${tag}` };
  if (!dryRun) return { problem: `the repository has no tag ${plain(tag, 40)} to build` };
  const head = git(root, ['rev-parse', '--verify', '--quiet', 'HEAD^{commit}']);
  if (head.status !== 0 || !/^[0-9a-f]{40}$/.test(head.stdout.trim())) return { problem: 'the repository has no commit to build' };
  return { commit: head.stdout.trim(), ref: 'HEAD' };
}

const sizeOf = (path) => {
  const stat = lstatSync(path);
  if (!stat.isDirectory()) return stat.size;
  return readdirSync(path).reduce((sum, n) => sum + sizeOf(join(path, n)), 0);
};

/** One-line-per-artefact table of what was made: [{ group, name, bytes, sha256 }] (a folder has no hash). */
function listArtefacts(out, name) {
  const rows = [];
  for (const group of GROUPS) {
    for (const file of expectedFiles(name)[group]) {
      const path = join(out, group, file);
      const isDir = statSync(path).isDirectory();
      rows.push({ group, name: file, bytes: sizeOf(path), sha256: isDir ? null : sha256(readFileSync(path)) });
    }
  }
  return rows;
}

/**
 * The step. Options (all for tests): buildDir, stages(info) -> the commands, readTools, now, random, scanNeedles.
 * Returns the step object { id, title, stopped, run(ctx) } for the STEPS list of prepare.mjs.
 */
export function createBuildStep({ buildDir = BUILD_DIR, stages = realStages, readTools = readToolchain, checkComponents = missingComponents, now = () => new Date(), random, scanNeedles } = {}) {
  return {
    id: 'build',
    title: 'build the store AAB, the open APKs, the unsigned store archive and the open IPA in a clean copy',
    stopped: 'No build result of this run is left.',
    async run(ctx) {
      const root = realpathSync(ctx.root);
      let version;
      try {
        version = computeVersion(ctx.tag);
      } catch (error) {
        return `the tag gives no version (${plain(error.message, 100)})`;
      }
      const found = resolveCommit(root, ctx.tag, ctx.dryRun);
      if (found.problem) return found.problem;
      const outRoot = join(root, 'build', 'release');
      const out = join(outRoot, version.name);
      const started = Date.now();
      const runId = makeRunId(now(), random);

      // 1. the folder: made by this run or not at all
      if (resolve(buildDir) !== buildDir) return `the build folder ${plain(buildDir, 80)} is not an absolute, normalised path`;
      try {
        mkdirSync(buildDir);
      } catch (error) {
        if (error.code === 'EEXIST') return `${buildDir} exists already, and this run did not make it, so it is left alone and nothing was built (is another build running? Look at it, then delete it by hand and start again)`;
        return `${buildDir} could not be created (${plain(error.code ?? error.message, 40)})`;
      }
      try {
        writeFileSync(join(buildDir, MARKER), `${runId}\n`, { flag: 'wx' });
      } catch (error) {
        try {
          rmSync(buildDir, { recursive: false });
        } catch {
          // an empty folder that could not be removed: reported below by the check of the marker
        }
        return `${buildDir} could not be marked as this run's (${plain(error.code ?? error.message, 40)})`;
      }

      const current = { child: null };
      let interrupted = null;
      const onSignal = (signal) => {
        interrupted = signal;
        current.child?.kill('SIGTERM');
      };
      const signals = ['SIGINT', 'SIGTERM', 'SIGHUP'];
      for (const s of signals) process.on(s, onSignal);
      let problem = null;
      try {
        problem = await work({ ctx, root, out, outRoot, version, found, runId, current, stages, readTools, checkComponents, scanNeedles, started, wasInterrupted: () => interrupted });
      } catch (error) {
        problem = `the build stopped unexpectedly (${plain(error.message, 160)})`;
      } finally {
        for (const s of signals) process.removeListener(s, onSignal);
        if (problem || interrupted) rmSync(out, { recursive: true, force: true });
        const left = removeOwnFolder(buildDir, runId);
        if (left) {
          ctx.io.write(`release-prepare: ${left}\n`);
          problem ??= left;
        }
      }
      if (interrupted && !problem) problem = `interrupted by ${interrupted}`;
      if (!problem) ctx.io.write(`build: removed ${buildDir}\n`);
      return problem;
    },
  };

  // The work inside the folder. Returns null or one sentence; the caller removes the folder and a failed result.
  async function work({ ctx, root, out, outRoot, version, found, runId, current, stages, readTools, checkComponents, scanNeedles, started, wasInterrupted }) {
    const say = (text) => ctx.io.write(`build: ${text}\n`);
    const copy = buildDir;
    const sh = (args, label) => {
      const r = git(copy, args);
      return r.status === 0 ? null : `${label} failed (${plain(lastLine(r.stderr || r.stdout || ''), 120)})`;
    };

    // 2. a clean copy of the commit: only committed content, with the marker kept out of the status
    say(`copying commit ${found.commit.slice(0, 12)} (${found.ref === 'HEAD' ? 'HEAD, a dry run without a tag' : ctx.tag}) into ${copy}`);
    for (const [args, label] of [
      [['init', '-q'], 'git init'],
      [['fetch', '-q', '--no-tags', root, found.ref], 'the copy of the commit'],
      [['-c', 'advice.detachedHead=false', 'checkout', '-q', '--detach', 'FETCH_HEAD'], 'the checkout'],
    ]) {
      const bad = sh(args, label);
      if (bad) return bad;
    }
    writeFileSync(join(copy, '.git', 'info', 'exclude'), `${MARKER}\n.home/\n.fvm-cache/\n`, { flag: 'a' });
    rmSync(join(copy, '.git', 'FETCH_HEAD'), { force: true });
    if (git(copy, ['rev-parse', 'HEAD']).stdout.trim() !== found.commit) return 'the copy is not the commit that was asked for';
    if (git(copy, ['status', '--porcelain', '--untracked-files=normal']).stdout.trim() !== '') return 'the copy is not clean right after the checkout';

    // 3. the tools against their pins, and the pin files as they are in this commit
    const pinsText = readFileSync(join(copy, 'tools', 'versions.env'), 'utf8');
    const pins = parsePins(pinsText);
    const toolchain = readTools({ cwd: copy, pins });
    const different = pinProblems(toolchain, pins);
    if (different.length) return `an installed tool differs from its pin in tools/versions.env: ${plain(different.join('; '), 300)}`;
    const absent = checkComponents();
    if (absent.length) return `a tool the build needs is missing: ${plain(absent.join('; '), 300)}`;
    const pinFiles = {};
    for (const file of PIN_FILES) {
      const path = join(copy, file);
      if (!existsSync(path)) return `${file} is not in commit ${found.commit.slice(0, 12)}`;
      pinFiles[file] = sha256(readFileSync(path));
    }
    say(`tools: ${Object.entries(toolchain).map(([k, v]) => `${k} ${v}`).join(', ')} (all as pinned)`);

    // 4. the builds, one after the other; the first failure stops the run
    // PUB_CACHE inside the copy: the Dart packages then sit under the neutral folder, not under the home folder, whose path
    // the compiled code and the debug symbols of the native packages would otherwise name (found by the first dry run).
    const env = { ...process.env, PWD: copy, PUB_CACHE: join(copy, '.pub-cache') };
    delete env.OLDPWD;
    const list = stages({ tag: ctx.tag, usesFvm: spawnSync('fvm', ['--version'], { stdio: 'ignore' }).status === 0, copy, flutterVersion: toolchain.flutter });
    for (const [i, stage] of list.entries()) {
      say(`stage ${i + 1}/${list.length} ${stage.id}: ${stage.title}`);
      const t = Date.now();
      const r = await runStreaming(stage.command, stage.args, { cwd: copy, env: { ...env, ...stage.env }, io: ctx.io, current });
      if (wasInterrupted()) return `interrupted during ${stage.id}`;
      if (r.status !== 0) {
        const why = r.status === null ? `could not be started (${plain(lastLine(r.output), 100)})` : `failed with exit code ${r.status}`;
        return `the stage ${stage.id} (${stage.title}) ${why}; it printed: ${plain(lastLine(r.output), 160)}`;
      }
      say(`stage ${stage.id} done in ${Math.round((Date.now() - t) / 1000)} s`);
    }

    // 5. what was built is what was asked for
    const built = join(copy, 'build', 'release');
    const missing = [];
    for (const [group, files] of Object.entries(expectedFiles(version.name))) {
      for (const file of files) if (!existsSync(join(built, group, file))) missing.push(`${group}/${file}`);
    }
    if (missing.length) return `the builds left no ${missing.join(', ')}`;
    for (const group of ['android-open', 'ios-open']) {
      let record;
      try {
        record = JSON.parse(readFileSync(join(built, group, RECORD_NAME), 'utf8'));
      } catch {
        return `${group}/${RECORD_NAME} is not readable`;
      }
      if (record.commit !== found.commit) return `${group} was built from ${plain(String(record.commit), 12)}, not from ${found.commit.slice(0, 12)}`;
      if (record.clean !== true) return `the copy changed during the ${group} build (its record says the source was not clean), so it is not the tagged commit any more`;
    }
    if (git(copy, ['status', '--porcelain', '--untracked-files=normal']).stdout.trim() !== '') return 'the copy is not clean after the builds, so what was built is not the tagged commit alone';

    // 6. the result, in the repository: an older result is replaced, a failed run leaves none
    rmSync(out, { recursive: true, force: true });
    mkdirSync(out, { recursive: true });
    for (const group of GROUPS) cpSync(join(built, group), join(out, group), { recursive: true, verbatimSymlinks: true });

    // 7. the proof: nothing of this Mac inside any artefact
    say('searching the inside of every artefact for the user name and the paths of this Mac');
    const list2 = scanNeedles ?? needles({ roots: [ctx.root, root] });
    const scan = scanArtefacts(GROUPS.map((g) => join(out, g)), list2);
    say(`searched ${scan.files} files, ${Math.round(scan.bytes / 1e6)} MB, archives opened inside archives: ${scan.found.length} hits, ${scan.unreadable.length} unreadable`);
    if (scan.found.length || scan.unreadable.length) {
      for (const f of scan.found.slice(0, 60)) say(`FOUND ${f.found} in ${f.where}: ${JSON.stringify(f.sample).slice(0, 200)}`);
      for (const u of scan.unreadable.slice(0, 20)) say(`UNREADABLE ${u}`);
      const first = scan.found[0];
      return scan.found.length
        ? `an artefact holds ${first.found} (${plain(first.where, 140)}) and ${scan.found.length - 1} more hits; the result was removed`
        : `an artefact could not be searched (${plain(scan.unreadable[0], 140)}); the result was removed`;
    }

    // 8. the builder identity
    const identity = { format: 1, tag: ctx.tag, commit: found.commit, run: runId, toolchain, pinFiles };
    const text = `${JSON.stringify(identity, null, 2)}\n`;
    try {
      parseIdentity(text);
    } catch (error) {
      return `${IDENTITY_NAME} would not be valid: ${plain(error.problems?.[0] ?? error.message, 160)}`;
    }
    writeFileSync(join(out, IDENTITY_NAME), text);
    say(`${IDENTITY_NAME} written for run ${runId}`);
    for (const row of listArtefacts(out, version.name)) say(`  ${row.group}/${row.name}  ${(row.bytes / 1e6).toFixed(1)} MB${row.sha256 ? `  ${row.sha256}` : ''}`);
    say(`done in ${Math.round((Date.now() - started) / 1000)} s; result in ${plain(out, 200)}`);
    return null;
  }
}

export const BUILD_STEP = createBuildStep();
