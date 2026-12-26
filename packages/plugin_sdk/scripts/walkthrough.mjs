// Entry of `npm run test:walkthrough`: the CI runner for WALKTHROUGH.md. It takes the commands from the document
// (every line of its `sh` blocks, see dist/docs/walkthrough.js), runs them in order in a fresh temporary folder under
// os.tmpdir(), with `golpo-plugin` bound to this package's bin, and stops at the first command that exits non-zero,
// printing that command and its output. npm runs offline, so a step that needs the network fails. The temporary folder
// is removed at the end whatever happened.
//
// A `cd <dir>` line is applied by this runner, because each command runs in its own shell.
//
// With `--tutorial` (`npm run test:tutorial`) the same runner runs docs/plugins/guides/getting-started.md instead:
// every `sh run` block in order, in a clean temporary folder (or the folder given with `--workdir`, which is kept), with
// no network. Before the first step it builds the SDK package file with `npm pack` into that folder, and an `npm` or `npx`
// command that names `@golpoaudio/plugin-sdk` gets that file instead of the registry's package. After each step it compares the output with the page's `text output` block (rules in
// dist/docs/walkthrough.js: exact lines, the folder shown as `<work>`, `{{name}}` for values that vary) and stops at the
// first command that fails or output that differs, naming the step. `--docs <dir>` names another docs/plugins folder.
//
// With `--skill` (`npm run test:skill`) it runs the commands of the golpo-plugin agent skill (skills/golpo-plugin/SKILL.md,
// or the file given with `--file`): every `sh run` block in order, in a clean temporary folder, with `golpo-plugin` bound to
// this package's bin and no network. The skill's first block scaffolds the project, so the later blocks run against a fresh
// template project. Any `golpo-plugin <command>` the skill names anywhere must be a command of the CLI. It stops at the first
// command that exits non-zero, naming the file and line. It compares no output.
import { spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { COMMANDS } from '../dist/cli.js';
import { compareTutorialOutput, extractTutorialSteps, extractWalkthroughCommands } from '../dist/docs/walkthrough.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const walkthrough = resolve(packageRoot, 'WALKTHROUGH.md');
const bin = resolve(packageRoot, 'bin', 'golpo-plugin.js');

const quote = (text) => `'${text.replace(/'/g, `'\\''`)}'`;

function fail(where, command, detail) {
  console.error(`${skillMode ? 'skill' : tutorialMode ? 'tutorial' : 'walkthrough'} failed at ${where}`);
  console.error(`$ ${command}`);
  console.error(detail);
  process.exitCode = 1;
}

const argv = process.argv.slice(2);
const flagValue = (name) => {
  const at = argv.indexOf(name);
  return at >= 0 ? argv[at + 1] : undefined;
};
const tutorialMode = argv.includes('--tutorial');
const skillMode = argv.includes('--skill');

const baseEnv = (extraPath) => {
  const env = {
    ...process.env,
    PATH: extraPath === undefined ? (process.env.PATH ?? '') : `${extraPath}${delimiter}${process.env.PATH ?? ''}`,
    npm_config_offline: 'true',
    npm_config_audit: 'false',
    npm_config_fund: 'false',
    npm_config_update_notifier: 'false',
    // `npm run --silent` (how the BDD step starts this script) sets it to silent for child npm commands: the output must not depend on it.
    npm_config_loglevel: 'notice',
  };
  delete env.GOLPO_PLUGIN_KEY;
  return env;
};

const ordinal = (n) => `${n}${n % 100 >= 11 && n % 100 <= 13 ? 'th' : (['th', 'st', 'nd', 'rd'][n % 10] ?? 'th')}`;

function runTutorial() {
  const docs = resolve(flagValue('--docs') ?? join(packageRoot, '..', '..', 'docs', 'plugins'));
  const page = join(docs, 'guides', 'getting-started.md');
  if (!existsSync(page)) {
    console.error(`tutorial failed: ${page} not found`);
    process.exitCode = 1;
    return;
  }
  let steps;
  try {
    steps = extractTutorialSteps(readFileSync(page, 'utf8'));
  } catch (e) {
    console.error(`tutorial failed: guides/getting-started.md: ${e.message}`);
    process.exitCode = 1;
    return;
  }
  if (steps.length === 0) {
    console.error('tutorial failed: guides/getting-started.md has no `sh run` blocks');
    process.exitCode = 1;
    return;
  }
  const given = flagValue('--workdir');
  const root = given === undefined ? mkdtempSync(join(tmpdir(), 'golpo-tutorial-')) : resolve(given);
  mkdirSync(root, { recursive: true });
  try {
    const work = realpathSync(root);
    const env = baseEnv();
    const packed = spawnSync('npm', ['pack', '--ignore-scripts', '--pack-destination', work, '--silent'], { cwd: packageRoot, env, encoding: 'utf8' });
    if (packed.status !== 0) {
      console.error(`tutorial failed: npm pack of the SDK exited ${packed.status}\n${packed.stdout}${packed.stderr}`);
      process.exitCode = 1;
      return;
    }
    console.log(`built the SDK package file ${packed.stdout.trim()} in the working folder`);
    const tarball = join(work, packed.stdout.trim().split('\n').at(-1));
    // The page installs from the registry; offline, the same command takes the file built above.
    const fromFile = (text) =>
      /^(npm|npx)\s/.test(text) ? text.replace(/(?<=\s)@golpoaudio\/plugin-sdk(?=\s|$)/g, () => quote(tarball)) : text;
    let cwd = work;
    for (const step of steps) {
      const where = `guides/getting-started.md:${step.line}`;
      let printed = '';
      for (const { text } of step.commands) {
        console.log(`$ ${text}`);
        const target = /^cd\s+(\S+)$/.exec(text);
        if (target !== null) {
          const next = resolve(cwd, target[1]);
          if (!statSync(next, { throwIfNoEntry: false })?.isDirectory()) {
            fail(`step ${step.number}, the ${ordinal(step.number)} \`sh run\` block (${where})`, text, `no such directory: ${next}`);
            return;
          }
          cwd = next;
          continue;
        }
        if (/^cd(\s|$)/.test(text)) {
          fail(`step ${step.number}, the ${ordinal(step.number)} \`sh run\` block (${where})`, text, 'only `cd <directory>` is supported in the tutorial');
          return;
        }
        const result = spawnSync('/bin/sh', ['-c', `exec 2>&1; ${fromFile(text)}`], { cwd, env, encoding: 'utf8' });
        const output = result.stdout ?? '';
        process.stdout.write(output);
        if (result.error !== undefined || result.status !== 0) {
          const status = result.error !== undefined ? result.error.message : `exit ${result.status ?? `signal ${result.signal}`}`;
          fail(`step ${step.number}, the ${ordinal(step.number)} \`sh run\` block (${where})`, text, status);
          return;
        }
        printed += output;
      }
      const normalised = printed.split(work).join('<work>');
      const difference = compareTutorialOutput(step.expected, normalised);
      if (difference !== undefined) {
        fail(`step ${step.number}, the ${ordinal(step.number)} \`sh run\` block (${where})`, step.commands.map((c) => c.text).join('; '), `the output differs from the page: ${difference}`);
        return;
      }
    }
    console.log(`tutorial passed: ${steps.length} steps ran in a clean folder and printed the output the page shows`);
  } finally {
    if (given === undefined) rmSync(root, { recursive: true, force: true });
  }
}

function runSkill() {
  const file = resolve(flagValue('--file') ?? join(packageRoot, 'skills', 'golpo-plugin', 'SKILL.md'));
  const name = file.startsWith(`${packageRoot}/`) ? file.slice(packageRoot.length + 1) : file;
  const stop = (message) => {
    console.error(`skill failed: ${message}`);
    process.exitCode = 1;
  };
  if (!existsSync(file)) return stop(`${file} not found`);
  const source = readFileSync(file, 'utf8');
  for (const [at, line] of source.split('\n').entries()) {
    for (const m of line.matchAll(/(?:`|^)golpo-plugin\s+([a-z][a-z-]*)/g)) {
      if (!COMMANDS.includes(m[1])) return stop(`${name}:${at + 1}: \`golpo-plugin ${m[1]}\` is not a command of the CLI (${COMMANDS.join(', ')})`);
    }
  }
  let steps;
  try {
    steps = extractTutorialSteps(source);
  } catch (e) {
    return stop(`${name}: ${e.message}`);
  }
  if (steps.length === 0 || !steps.some((st) => st.commands.some((c) => c.text.startsWith('golpo-plugin init '))))
    return stop(`${name} has no \`sh run\` block that scaffolds a project with golpo-plugin init`);
  const root = mkdtempSync(join(tmpdir(), 'golpo-skill-'));
  try {
    const binDir = join(root, 'bin');
    mkdirSync(binDir);
    const shim = join(binDir, 'golpo-plugin');
    writeFileSync(shim, `#!/bin/sh\nexec ${quote(process.execPath)} ${quote(bin)} "$@"\n`);
    chmodSync(shim, 0o755);
    const env = baseEnv(binDir);
    let cwd = join(root, 'work');
    mkdirSync(cwd);
    let done = 0;
    for (const step of steps) {
      for (const { line, text } of step.commands) {
        const where = `${name}:${line}`;
        console.log(`$ ${text}`);
        const target = /^cd\s+(\S+)$/.exec(text);
        if (target !== null) {
          const next = resolve(cwd, target[1]);
          if (!statSync(next, { throwIfNoEntry: false })?.isDirectory()) return fail(where, text, `no such directory: ${next}`);
          cwd = next;
          done++;
          continue;
        }
        if (/^cd(\s|$)/.test(text)) return fail(where, text, 'only `cd <directory>` is supported');
        const result = spawnSync('/bin/sh', ['-c', `exec 2>&1; ${text}`], { cwd, env, encoding: 'utf8' });
        process.stdout.write(result.stdout ?? '');
        if (result.error !== undefined || result.status !== 0) {
          return fail(where, text, result.error !== undefined ? result.error.message : `exit ${result.status ?? `signal ${result.signal}`}`);
        }
        done++;
      }
    }
    console.log(`skill passed: ${done} commands of ${name} ran in a freshly scaffolded project, offline`);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

const commands = tutorialMode || skillMode ? [] : extractWalkthroughCommands(readFileSync(walkthrough, 'utf8'));
if (skillMode) {
  runSkill();
} else if (tutorialMode) {
  runTutorial();
} else if (commands.length === 0) {
  console.error('walkthrough failed: WALKTHROUGH.md has no sh commands to run');
  process.exitCode = 1;
} else {
  const root = mkdtempSync(join(tmpdir(), 'golpo-walkthrough-'));
  try {
    const binDir = join(root, 'bin');
    mkdirSync(binDir);
    const shim = join(binDir, 'golpo-plugin');
    writeFileSync(shim, `#!/bin/sh\nexec ${quote(process.execPath)} ${quote(bin)} "$@"\n`);
    chmodSync(shim, 0o755);
    const env = {
      ...process.env,
      PATH: `${binDir}${delimiter}${process.env.PATH ?? ''}`,
      npm_config_offline: 'true',
      npm_config_audit: 'false',
      npm_config_fund: 'false',
      npm_config_update_notifier: 'false',
    };
    delete env.GOLPO_PLUGIN_KEY;
    let cwd = join(root, 'work');
    mkdirSync(cwd);
    let done = 0;
    for (const { line, text } of commands) {
      const where = `WALKTHROUGH.md:${line}`;
      const cd = /^cd(\s|$)/.exec(text);
      if (cd !== null) {
        const target = /^cd\s+(\S+)$/.exec(text);
        if (target === null) {
          fail(where, text, 'only `cd <directory>` is supported in the walkthrough');
          break;
        }
        const next = resolve(cwd, target[1]);
        if (!statSync(next, { throwIfNoEntry: false })?.isDirectory()) {
          fail(where, text, `no such directory: ${next}`);
          break;
        }
        cwd = next;
        console.log(`$ ${text}`);
        done++;
        continue;
      }
      console.log(`$ ${text}`);
      const result = spawnSync('/bin/sh', ['-c', text], { cwd, env, encoding: 'utf8' });
      if (result.error !== undefined || result.status !== 0) {
        const status = result.error !== undefined ? result.error.message : `exit ${result.status ?? `signal ${result.signal}`}`;
        fail(where, text, `${status}\n${result.stdout ?? ''}${result.stderr ?? ''}`);
        break;
      }
      process.stdout.write(result.stdout ?? '');
      process.stderr.write(result.stderr ?? '');
      done++;
    }
    if (process.exitCode !== 1) console.log(`walkthrough passed: ${done} of ${commands.length} commands ran in a clean temporary folder`);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}
