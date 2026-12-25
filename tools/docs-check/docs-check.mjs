#!/usr/bin/env node
// Documentation check (task FND-210): extracts the fenced shell blocks of a Markdown document that
// carries the marker line `<!-- docs-check -->` (outside any fence) and runs each block.
//
// Usage: node tools/docs-check/docs-check.mjs [--root <dir>] [--timeout <seconds>] [file.md ...]
//   no files: every marked document among README.md, AGENTS.md and docs/**/*.md under the root.
//   A file without the marker is ignored (named as skipped, never run).
//
// Blocks: fences of three or more backticks or tildes (indented or nested in a longer fence are
// handled as CommonMark does) whose language is sh, bash, shell or zsh. Other languages are not run.
//
// Fence notes: words after the language on the opening fence line (a fence opened as three backticks
// followed by `sh expect-exit=2`). At most one note per block; they apply to shell blocks only.
//   expect-exit=N  N is a decimal 0 to 255, no sign, no leading zeros. The block is run as usual and
//                  passes only if it exits with exactly N; any other code (including 0) fails. A timeout
//                  still fails. The refusals still apply.
//   no-check       The block is never run and never scanned for refusals. It is listed as
//                  `SKIP <doc> block <n> line <l> (no-check)` and counted in the summary.
// An unknown word, both notes together, a repeated note or a malformed number make the whole document
// fail before anything runs, so a typo cannot silently turn a check off.
//
// Each block runs as `bash -eu -o pipefail -c <block>` from the root, with a minimal environment
// (see buildEnv) and a per-block timeout (default 600 s). Before ANY block of a document runs, every
// block is scanned for forbidden commands (see REFUSALS); one hit refuses the whole document.
//
// Exit: 0 all marked documents pass; 1 a block failed, timed out or a document was refused;
// 2 usage error.
import { spawn } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const MARKER = '<!-- docs-check -->';
export const SHELL_LANGS = new Set(['sh', 'bash', 'shell', 'zsh']);
export const DEFAULT_TIMEOUT_S = 600;

// [pattern, why]. Matched per line of a block; comment lines are skipped.
export const REFUSALS = [
  [/(^|[\s;&|(`/])sudo(\s|$)/, 'sudo'],
  [/(^|[\s;&|(`/])adb(\s|$)/, 'adb (no device access from a check)'],
  [/(^|[\s;&|(`/])(podman|docker|docker-compose)(\s|$)/, 'a container engine'],
  [/\bmake\s+(\S+\s+)*(container-\S+|install-android\S*|run-android\S*|android-smoke|ios-smoke)\b/, 'a make target that needs a container engine or a device'],
  [/\bgit\s+(\S+\s+)*push\b/, 'git push'],
  [/\brm\s+(-\w+\s+)*-\w*[rR]\w*\s+(-\w+\s+)*(\/|~|\$HOME|\$\{HOME\}|\*)(\s|\/|$)/, 'a recursive remove of /, ~, $HOME or *'],
  [/\b(curl|wget)\b[^\n]*\|\s*(sudo\s+)?(ba|z)?sh\b/, 'a network installer piped to a shell'],
  [/\b(brew|apt|apt-get|yum|dnf|pacman)\s+install\b/, 'a system package install'],
  [/\b(pip3?|pipx|gem)\s+install\b/, 'a network package install'],
  [/\bnpm\s+(install|i)\s+(\S+\s+)*(-g|--global)\b/, 'a global npm install'],
];

const SECRET_NAME = /(KEY|TOKEN|SECRET|PASSWORD|PASSWD|PASSPHRASE|CREDENTIAL|AUTH|COOKIE|SESSION)/i;
const ENV_ALLOW = [
  /^(PATH|HOME|USER|LOGNAME|SHELL|TERM|TMPDIR|TZ|LANG|PUB_CACHE|ANDROID_HOME|ANDROID_SDK_ROOT|JAVA_HOME|GRADLE_USER_HOME)$/,
  /^LC_[A-Z_]+$/,
  /^FVM_[A-Z_]+$/,
];

/** Allow-list of variables, minus anything whose name suggests a secret. */
export function buildEnv(source = process.env) {
  const env = {};
  for (const [k, v] of Object.entries(source)) {
    if (v === undefined || SECRET_NAME.test(k)) continue;
    if (ENV_ALLOW.some((re) => re.test(k))) env[k] = v;
  }
  env.CI_DOCS_CHECK = '1';
  return env;
}

/**
 * Parses the words after the language of a fence: { note, error }. note is null, { kind: 'no-check' }
 * or { kind: 'expect-exit', code }; error is a message when the words are not a valid note.
 */
export function parseNotes(words) {
  if (words.length === 0) return { note: null };
  if (words.length > 1) return { note: null, error: `only one fence note is allowed, found: ${words.join(' ')}` };
  const w = words[0];
  if (w === 'no-check') return { note: { kind: 'no-check' } };
  if (w.startsWith('expect-exit=')) {
    const n = w.slice('expect-exit='.length);
    if (/^(0|[1-9]\d{0,2})$/.test(n) && Number(n) <= 255) return { note: { kind: 'expect-exit', code: Number(n) } };
    return { note: null, error: `bad number in ${w} (a decimal 0 to 255 is needed)` };
  }
  return { note: null, error: `unknown fence note ${w} (known: expect-exit=N, no-check)` };
}

/** Parses a document: { marked, blocks: [{ index, line, lang, script, note, error }] } (index counts shell blocks). */
export function parseDocument(text) {
  const lines = text.split(/\r?\n/);
  let marked = false;
  const blocks = [];
  let open = null;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (!open) {
      const m = /^( *)(`{3,}|~{3,})\s*([^\s`]*)([^`]*)$/.exec(line);
      if (m) {
        open = { indent: m[1].length, ch: m[2][0], len: m[2].length, lang: m[3].toLowerCase(), words: m[4].trim().split(/\s+/).filter(Boolean), line: i + 1, body: [] };
      } else if (line.trim() === MARKER) {
        marked = true;
      }
      continue;
    }
    const close = new RegExp(`^ *\\${open.ch}{${open.len},}\\s*$`).exec(line);
    if (close) {
      if (SHELL_LANGS.has(open.lang)) {
        const { note, error } = parseNotes(open.words);
        blocks.push({ index: blocks.length + 1, line: open.line, lang: open.lang, script: open.body.join('\n') + '\n', note, error });
      }
      open = null;
    } else {
      const strip = Math.min(open.indent, /^ */.exec(line)[0].length);
      open.body.push(line.slice(strip));
    }
  }
  return { marked, blocks };
}

/** Returns [{ block, line, why, text }] for every forbidden command found. */
export function findRefusals(blocks) {
  const out = [];
  for (const b of blocks) {
    if (b.note?.kind === 'no-check') continue;
    b.script.split('\n').forEach((l, n) => {
      if (/^\s*#/.test(l)) return;
      // Quotes are dropped before matching, so `rm -rf "$HOME"` is seen as `rm -rf $HOME`.
      const bare = l.replace(/["']/g, '');
      for (const [re, why] of REFUSALS) {
        if (re.test(l) || re.test(bare)) out.push({ block: b.index, line: b.line + 1 + n, why, text: l.trim() });
      }
    });
  }
  return out;
}

function runBlock(script, { cwd, env, timeoutMs }) {
  return new Promise((done) => {
    const child = spawn('bash', ['-eu', '-o', 'pipefail', '-c', script], {
      cwd, env, detached: true, stdio: ['ignore', 'pipe', 'pipe'],
    });
    let out = '';
    let timedOut = false;
    const grab = (d) => { out += d; if (out.length > 200000) out = out.slice(-100000); };
    child.stdout.on('data', grab);
    child.stderr.on('data', grab);
    const timer = setTimeout(() => {
      timedOut = true;
      try { process.kill(-child.pid, 'SIGKILL'); } catch { /* already gone */ }
    }, timeoutMs);
    child.on('close', (code, signal) => {
      clearTimeout(timer);
      done({ code, signal, timedOut, out });
    });
    child.on('error', (e) => {
      clearTimeout(timer);
      done({ code: 127, signal: null, timedOut: false, out: String(e) });
    });
  });
}

/** Checks one document: { status: 'skipped'|'passed'|'failed'|'refused', blocks, messages }. */
export async function checkDocument(path, { root, timeoutS = DEFAULT_TIMEOUT_S, env = buildEnv(), log = () => {} } = {}) {
  const name = relative(root, path) || path;
  const { marked, blocks } = parseDocument(readFileSync(path, 'utf8'));
  if (!marked) {
    log(`SKIP ${name} (no ${MARKER} marker)`);
    return { status: 'skipped', blocks: 0, messages: [] };
  }
  const bad = blocks.filter((b) => b.error);
  if (bad.length) {
    const messages = bad.map((b) => `INVALID ${name} block ${b.index} line ${b.line}: ${b.error}`);
    messages.forEach((m) => log(m));
    log(`INVALID ${name}: nothing was run`);
    return { status: 'failed', blocks: blocks.length, skipped: 0, messages };
  }
  const refusals = findRefusals(blocks);
  if (refusals.length) {
    const messages = refusals.map((r) => `REFUSED ${name} block ${r.block} line ${r.line}: ${r.why}: ${r.text}`);
    messages.forEach((m) => log(m));
    log(`REFUSED ${name}: nothing was run`);
    return { status: 'refused', blocks: blocks.length, skipped: 0, messages };
  }
  let skipped = 0;
  for (const b of blocks) {
    if (b.note?.kind === 'no-check') {
      skipped++;
      log(`SKIP ${name} block ${b.index} line ${b.line} (no-check)`);
      continue;
    }
    const expected = b.note?.kind === 'expect-exit' ? b.note.code : 0;
    const r = await runBlock(b.script, { cwd: root, env, timeoutMs: timeoutS * 1000 });
    if (r.timedOut || r.code !== expected) {
      const why = r.timedOut
        ? `timed out after ${timeoutS} s`
        : b.note
          ? `expected exit ${expected}, got ${r.code ?? r.signal}`
          : `exit ${r.code ?? r.signal}`;
      const m = `FAIL ${name} block ${b.index} line ${b.line}: ${why}`;
      log(m);
      log(r.out.trimEnd());
      return { status: 'failed', blocks: blocks.length, skipped, messages: [m] };
    }
    log(b.note ? `PASS ${name} block ${b.index} line ${b.line} (expect-exit=${expected}, got ${expected})` : `PASS ${name} block ${b.index} line ${b.line}`);
  }
  return { status: 'passed', blocks: blocks.length, skipped, messages: [] };
}

function discover(root) {
  const found = [];
  for (const f of ['README.md', 'AGENTS.md']) if (existsSync(join(root, f))) found.push(join(root, f));
  const walk = (d) => {
    for (const e of readdirSync(d).sort()) {
      const p = join(d, e);
      if (statSync(p).isDirectory()) walk(p);
      else if (e.endsWith('.md')) found.push(p);
    }
  };
  if (existsSync(join(root, 'docs'))) walk(join(root, 'docs'));
  return found;
}

export async function main(argv) {
  let root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
  let timeoutS = DEFAULT_TIMEOUT_S;
  const files = [];
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--root') root = resolve(argv[++i] ?? '');
    else if (argv[i] === '--timeout') timeoutS = Number(argv[++i]);
    else if (argv[i].startsWith('--')) { console.error(`docs-check: unknown option ${argv[i]}`); return 2; }
    else files.push(resolve(argv[i]));
  }
  if (!(timeoutS > 0)) { console.error('docs-check: --timeout needs a positive number of seconds'); return 2; }
  for (const f of files) if (!existsSync(f)) { console.error(`docs-check: no such file ${f}`); return 2; }
  const targets = files.length ? files : discover(root);
  let bad = 0;
  let ran = 0;
  let skippedBlocks = 0;
  for (const t of targets) {
    const r = await checkDocument(t, { root, timeoutS, log: (m) => console.log(m) });
    if (r.status === 'failed' || r.status === 'refused') bad++;
    if (r.status === 'passed') ran++;
    skippedBlocks += r.skipped ?? 0;
  }
  console.log(`docs-check: ${bad ? 'FAIL' : 'PASS'} (${ran} documents run, ${bad} bad, ${skippedBlocks} blocks skipped)`);
  return bad ? 1 : 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).then((c) => process.exit(c));
}
