// Rehearses the release key runbook of docs/releasing.md (add-open-distribution tasks 2.7 and 4.18): runs the very commands
// the owner will type, in their order, with two THROWAWAY keys named TEST ONLY, and deletes everything afterwards. `make
// docs-check` starts it through the one checked block of that document; the owner may start it to see the steps work.
//
//   node tools/release/rehearse-key.mjs            exit 0: every command did what the runbook says
//
// It cannot touch an existing key:
// - everything happens in a new temp folder, which is also HOME (for Java too, which ignores HOME on a Mac), the current
//   folder and the git repository of the rehearsal;
// - the folders are variables in the runbook (KEYS, STICK). KEYS comes from the runbook's own line and must then lie in
//   the temp HOME; STICK, the USB stick, is replaced by a temp folder; NAME is replaced by TEST ONLY;
// - tools/release/sign-release.sh is the real one, started from the repository of the rehearsal. It is given one option more
//   than the owner types, --passphrase-stdin, because a rehearsal has no terminal; its tests cover the typing on one;
// - before anything runs, a command that names any other place (an absolute path, ~, $HOME, ..) refuses the whole run.
//
// What it reads, between `<!-- runbook:start -->` and `<!-- runbook:end -->`:
//   ```sh no-check      a command of the owner (`no-check` keeps docs-check itself from running it on the real folders)
//   ```text             lines that must appear, in this order, in the output of the command before it; `…` is anything
//   <!-- rehearsal: types password, new password -->   what is typed at the prompts of the next command
//   <!-- rehearsal: the Mac's file is gone -->         the key files are deleted before the next command
//   <!-- rehearsal: skip, <reason> -->                 the next command is not run; it is listed
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { randomBytes } from 'node:crypto';
import { tmpdir } from 'node:os';
import { dirname, join, resolve, sep } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { findRefusals, parseDocument } from '../docs-check/docs-check.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const RUNBOOK = resolve(here, '../../docs/releasing.md');
export const TEST_NAME = 'TEST ONLY rehearsal key';
const KEY_FILES = ['golpo-open-release.p12', 'golpo-release.key'];
const SIGN_RELEASE = 'tools/release/sign-release.sh';
/** The two commands of it that need no release; everything else it does is not for a rehearsal. */
const KEY_COMMAND = new RegExp(`(^|\\s)${SIGN_RELEASE.replaceAll('.', '\\.')} (new-key|public-key)(?= --key "\\$(KEYS|STICK)/)`);
const ASSIGNMENT = /^([A-Z]+)="([^"`\\]*)"$/;

/** The steps of the runbook: [{ line, script, sees, types, gone, skip }]. */
export function parseRunbook(text) {
  const [start, end] = ['start', 'end'].map((w) => text.indexOf(`<!-- runbook:${w} -->`));
  if (start < 0 || end < start) throw new Error('the document has no runbook between <!-- runbook:start --> and <!-- runbook:end -->');
  const offset = text.slice(0, start).split('\n').length - 1;
  const lines = text.slice(start, end).split('\n');
  const steps = [];
  let next = {};
  for (let i = 0; i < lines.length; i++) {
    const note = /^\s*<!-- rehearsal: (.*) -->$/.exec(lines[i])?.[1];
    const fence = /^(\s*)```(.*)$/.exec(lines[i]);
    if (note !== undefined) {
      if (note.startsWith('types ')) next.types = note.slice(6).split(',').map((w) => w.trim());
      else if (note === "the Mac's file is gone") next.gone = true;
      else if (note.startsWith('skip, ')) next.skip = note.slice(6);
      else throw new Error(`line ${offset + i + 1}: unknown rehearsal note "${note}"`);
    }
    if (!fence) continue;
    const line = offset + i + 1;
    const body = [];
    while (++i < lines.length && lines[i].trim() !== '```') body.push(lines[i].slice(fence[1].length));
    if (fence[2] === 'sh no-check') {
      steps.push({ line, script: body.join('\n'), sees: [], ...next });
      next = {};
    } else if (fence[2] === 'text' && steps.length) steps.at(-1).sees.push(...body);
    else throw new Error(`line ${line}: a runbook block is \`\`\`sh no-check or \`\`\`text`);
  }
  if (!steps.length) throw new Error('the runbook holds no command');
  return steps;
}

/** What must not be in a rehearsed command: the reasons, as text. */
export function unsafe(steps) {
  const bad = findRefusals(parseDocument(steps.map((s) => `\`\`\`sh\n${s.script}\n\`\`\``).join('\n')).blocks).map((r) => `${r.why}: ${r.text}`);
  for (const { line, script, skip } of steps) {
    const say = (why) => bad.push(`line ${line}: ${why}: ${script}`);
    if (script.includes('\n')) say('one command per block');
    if (script.includes('#')) say('a comment is an error when pasted into a Mac terminal');
    if (skip || ASSIGNMENT.test(script)) continue;
    if (/(^|[\s"'=:<>])[/~]|\.\.|\$\{?HOME|`|\$\(/.test(script)) say('a place outside $KEYS and $STICK');
    if (/\bkeytool\b/.test(script) && !/ -(keystore|file) "\$(KEYS|STICK)\//.test(script)) say('keytool without an explicit file would use the default keystore');
    if (script.includes('sign-release') && !KEY_COMMAND.test(script)) say('sign-release.sh other than new-key or public-key with an explicit --key');
    if (/-(store|key)pass\b|:env\b|:file\b|--pass/.test(script)) say('a password is typed, never part of a command');
  }
  return bad;
}

/** The expected lines in this order, `…` standing for anything: the first one that is missing, or null. */
export function missingLine(sees, out) {
  let at = 0;
  for (const want of sees) {
    const re = new RegExp(want.trim().split('…').map((p) => p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('.*'), 'g');
    re.lastIndex = at;
    if (!re.test(out)) return want.trim();
    at = re.lastIndex;
  }
  return null;
}

const inside = (path, dir) => `${path}${sep}`.startsWith(`${dir}${sep}`) && !path.split(sep).includes('..');
const word = () => randomBytes(12).toString('hex');

/** Runs the runbook. `inspect` sees { home, repo, keys, stick, password } after the last step, before all is deleted. */
export function rehearse({ text = readFileSync(RUNBOOK, 'utf8'), say = () => {}, inspect = () => {} } = {}) {
  const steps = parseRunbook(text);
  const refused = unsafe(steps);
  if (refused.length) throw new Error(`nothing was run, the runbook holds what a rehearsal must not run:\n  ${refused.join('\n  ')}`);
  const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-key-rehearsal-')));
  const remove = () => rmSync(base, { recursive: true, force: true });
  process.once('exit', remove);
  try {
    const [home, repo, tmp, stick] = ['home', 'golpo', 'tmp', 'stick'].map((n) => join(base, n));
    for (const d of [home, tmp, stick, join(repo, 'tools/release')]) mkdirSync(d, { recursive: true });
    const env = {
      HOME: home, TMPDIR: tmp, PATH: process.env.PATH, JAVA_TOOL_OPTIONS: `-Duser.home=${home}`,
      GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_SYSTEM: '/dev/null', GIT_CEILING_DIRECTORIES: base,
      ...Object.fromEntries(['AUTHOR', 'COMMITTER'].flatMap((w) => [[`GIT_${w}_NAME`, 'rehearsal'], [`GIT_${w}_EMAIL`, 'rehearsal@example.invalid']])),
      ...Object.fromEntries(['LANG', 'LC_ALL', 'JAVA_HOME'].filter((k) => process.env[k]).map((k) => [k, process.env[k]])),
    };
    // zsh is the shell of a Mac terminal; -f leaves the user's own settings out
    const zsh = spawnSync('zsh', ['-f', '-c', 'exit 0'], { env }).status === 0;
    const run = (script, input = '') => {
      const r = spawnSync(zsh ? 'zsh' : 'bash', [...(zsh ? ['-f'] : []), '-eu', '-o', 'pipefail', '-c', script], { cwd: repo, env, input, encoding: 'utf8', timeout: 120_000, killSignal: 'SIGKILL' });
      return { code: r.status, out: `${r.stdout}\n${r.stderr}` };
    };
    if (run('git init -q .').code !== 0) throw new Error('git init failed');
    writeFileSync(join(repo, SIGN_RELEASE), `#!/bin/sh\nexec '${join(here, 'sign-release.sh').replaceAll("'", "'\\''")}' "$@"\n`, { mode: 0o755 });
    let password = word();
    for (const step of steps) {
      const at = `line ${step.line}: ${step.script}`;
      if (step.skip) {
        say(`not run (${step.skip}): ${step.script}`);
        continue;
      }
      const name = ASSIGNMENT.exec(step.script)?.[1];
      if (name) {
        const r = run(`${step.script}; printf '<%s>' "$${name}"`);
        const value = /<(.*)>/.exec(r.out)?.[1];
        if (r.code !== 0 || !value) throw new Error(`${at}\n${r.out}`);
        if (name === 'KEYS' && !inside(value, home)) throw new Error(`${at}\nthe folder of the key is not in the temp HOME`);
        env[name] = { KEYS: value, STICK: stick, NAME: TEST_NAME }[name];
        if (!env[name]) throw new Error(`${at}\nunknown variable ${name}`);
        say(`ok  ${step.script}${name === 'KEYS' ? '' : `   (here: ${env[name]})`}`);
        continue;
      }
      if (step.gone) for (const file of KEY_FILES) rmSync(join(env.KEYS, file));
      let changed = null;
      const typed = (step.types ?? []).map((w) => {
        if (w === 'password') return password;
        if (w === 'new password') return (changed ??= word());
        throw new Error(`${at}\nunknown thing to type: ${w}`);
      });
      const r = run(step.script.replace(KEY_COMMAND, '$& --passphrase-stdin'), typed.map((t) => `${t}\n`).join(''));
      if (r.code !== 0) throw new Error(`${at}\nexit ${r.code}\n${r.out}`);
      const missing = missingLine(step.sees, r.out);
      if (missing !== null) throw new Error(`${at}\nthe runbook says you see "${missing}", but the output was:\n${r.out}`);
      if (changed) password = changed;
      say(`ok  ${step.script}`);
    }
    inspect({ home, repo, keys: env.KEYS, stick, password });
    return steps;
  } finally {
    remove();
    process.off('exit', remove);
    if (existsSync(base)) throw new Error(`could not delete the rehearsal folder ${base}`);
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) {
  for (const [signal, number] of [['SIGINT', 2], ['SIGTERM', 15], ['SIGHUP', 1]]) process.on(signal, () => process.exit(128 + number));
  try {
    rehearse({ say: (t) => process.stdout.write(`${t}\n`) });
    process.stdout.write('REHEARSAL PASS: every command works; both throwaway keys and their folder are deleted. Your real keys were not involved.\n');
  } catch (e) {
    process.stderr.write(`REHEARSAL FAIL: ${e.message}\n`);
    process.exitCode = 1;
  }
}
